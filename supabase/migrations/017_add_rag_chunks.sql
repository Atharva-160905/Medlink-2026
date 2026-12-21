-- Migration: 017_add_rag_chunks
-- Purpose: Enable pgvector hybrid RAG across medical documents and prescriptions
--          with strict per-patient RLS and stratified per-source retrieval.

-- 1. Enable pgvector extension
CREATE EXTENSION IF NOT EXISTS vector;

-- 2. Track extraction & indexing status on documents and prescriptions
ALTER TABLE public.documents
  ADD COLUMN IF NOT EXISTS extracted_text TEXT,
  ADD COLUMN IF NOT EXISTS rag_status TEXT NOT NULL DEFAULT 'pending'
    CHECK (rag_status IN ('pending', 'indexing', 'indexed', 'failed')),
  ADD COLUMN IF NOT EXISTS rag_error TEXT,
  ADD COLUMN IF NOT EXISTS rag_updated_at TIMESTAMPTZ;

ALTER TABLE public.prescriptions
  ADD COLUMN IF NOT EXISTS rag_status TEXT NOT NULL DEFAULT 'pending'
    CHECK (rag_status IN ('pending', 'indexing', 'indexed', 'failed')),
  ADD COLUMN IF NOT EXISTS rag_error TEXT,
  ADD COLUMN IF NOT EXISTS rag_updated_at TIMESTAMPTZ;

-- 3. Create vector chunks table partitioned by patient_id
CREATE TABLE IF NOT EXISTS public.medical_record_chunks (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  patient_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE NOT NULL,
  document_id UUID REFERENCES public.documents(id) ON DELETE CASCADE,
  prescription_id UUID REFERENCES public.prescriptions(id) ON DELETE CASCADE,
  doctor_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  source_type TEXT NOT NULL CHECK (source_type IN ('document', 'prescription')),
  source_title TEXT NOT NULL,
  report_date TIMESTAMPTZ,
  chunk_index INTEGER NOT NULL,
  content TEXT NOT NULL,
  metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
  fts TSVECTOR GENERATED ALWAYS AS (
    to_tsvector('english', coalesce(source_title, '') || ' ' || content)
  ) STORED,
  embedding VECTOR(768) NOT NULL,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  CONSTRAINT medical_record_chunks_source_check CHECK (
    (source_type = 'document' AND document_id IS NOT NULL AND prescription_id IS NULL)
    OR
    (source_type = 'prescription' AND prescription_id IS NOT NULL AND document_id IS NULL)
  )
);

CREATE INDEX IF NOT EXISTS idx_chunks_patient_source
  ON public.medical_record_chunks (patient_id, source_type);

CREATE INDEX IF NOT EXISTS idx_chunks_document
  ON public.medical_record_chunks (document_id)
  WHERE document_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_chunks_prescription
  ON public.medical_record_chunks (prescription_id)
  WHERE prescription_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_chunks_fts
  ON public.medical_record_chunks USING GIN (fts);

CREATE INDEX IF NOT EXISTS idx_chunks_embedding
  ON public.medical_record_chunks USING hnsw (embedding vector_cosine_ops);

-- 4. Strict Row Level Security on medical_record_chunks
ALTER TABLE public.medical_record_chunks ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Patients and active doctors can view medical chunks" ON public.medical_record_chunks;
CREATE POLICY "Patients and active doctors can view medical chunks" ON public.medical_record_chunks
  FOR SELECT TO authenticated
  USING (
    auth.uid() = patient_id
    OR (
      EXISTS (
        SELECT 1 FROM public.doctor_patient_links dpl
        WHERE dpl.doctor_id = auth.uid()
          AND dpl.patient_id = public.medical_record_chunks.patient_id
          AND dpl.status = 'active'
      )
      AND (
        source_type = 'document'
        OR doctor_id = auth.uid()
      )
    )
  );

DROP POLICY IF EXISTS "Patients can manage own document chunks" ON public.medical_record_chunks;
CREATE POLICY "Patients can manage own document chunks" ON public.medical_record_chunks
  FOR ALL TO authenticated
  USING (auth.uid() = patient_id AND source_type = 'document')
  WITH CHECK (auth.uid() = patient_id AND source_type = 'document');

DROP POLICY IF EXISTS "Doctors can manage own prescription chunks" ON public.medical_record_chunks;
CREATE POLICY "Doctors can manage own prescription chunks" ON public.medical_record_chunks
  FOR ALL TO authenticated
  USING (auth.uid() = doctor_id AND source_type = 'prescription')
  WITH CHECK (
    auth.uid() = doctor_id
    AND source_type = 'prescription'
    AND EXISTS (
      SELECT 1 FROM public.doctor_patient_links dpl
      WHERE dpl.doctor_id = auth.uid()
        AND dpl.patient_id = public.medical_record_chunks.patient_id
        AND dpl.status = 'active'
    )
  );

-- 5. Stratified Hybrid Retrieval RPC (SECURITY INVOKER so RLS is enforced!)
CREATE OR REPLACE FUNCTION public.match_medical_chunks(
  p_patient_id UUID,
  p_query_embedding VECTOR(768),
  p_query_text TEXT DEFAULT '',
  p_per_source_limit INTEGER DEFAULT 3,
  p_match_count INTEGER DEFAULT 12
)
RETURNS TABLE (
  id UUID,
  source_type TEXT,
  document_id UUID,
  prescription_id UUID,
  source_title TEXT,
  report_date TIMESTAMPTZ,
  chunk_index INTEGER,
  content TEXT,
  metadata JSONB,
  similarity DOUBLE PRECISION
)
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  IF p_patient_id IS NULL THEN
    RAISE EXCEPTION 'p_patient_id is required';
  END IF;

  RETURN QUERY
  WITH scored AS (
    SELECT
      c.id,
      c.source_type,
      c.document_id,
      c.prescription_id,
      c.source_title,
      c.report_date,
      c.chunk_index,
      c.content,
      c.metadata,
      (
        (1.0 - (c.embedding <=> p_query_embedding)) * 0.80
        + (
          CASE
            WHEN trim(coalesce(p_query_text, '')) <> '' THEN
              LEAST(ts_rank_cd(c.fts, websearch_to_tsquery('english', p_query_text)), 1.0) * 0.20
            ELSE 0.0
          END
        )
      )::DOUBLE PRECISION AS combined_score
    FROM public.medical_record_chunks c
    WHERE c.patient_id = p_patient_id
  ),
  stratified AS (
    SELECT
      s.*,
      ROW_NUMBER() OVER (
        PARTITION BY COALESCE(s.document_id, s.prescription_id)
        ORDER BY s.combined_score DESC
      ) AS source_rank
    FROM scored s
  )
  SELECT
    st.id,
    st.source_type,
    st.document_id,
    st.prescription_id,
    st.source_title,
    st.report_date,
    st.chunk_index,
    st.content,
    st.metadata,
    st.combined_score AS similarity
  FROM stratified st
  WHERE st.source_rank <= GREATEST(p_per_source_limit, 1)
  ORDER BY st.combined_score DESC
  LIMIT GREATEST(p_match_count, 1);
END;
$$;

REVOKE ALL ON FUNCTION public.match_medical_chunks(UUID, VECTOR(768), TEXT, INTEGER, INTEGER) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.match_medical_chunks(UUID, VECTOR(768), TEXT, INTEGER, INTEGER) TO authenticated;
