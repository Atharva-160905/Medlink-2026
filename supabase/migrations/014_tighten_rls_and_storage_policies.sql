-- Migration: 014_tighten_rls_and_storage_policies
-- Purpose:
--   1. Remove public USING (true) access on public.profiles so medical fields
--      (allergies, medical_conditions, emergency_notes, age, sex) are only readable
--      by the user themselves or doctors with an ACTIVE link.
--   2. Prevent doctors from inserting active links or self-approving pending links.
--   3. Provide safe SECURITY DEFINER RPCs for public_id lookup and link directory display
--      without exposing sensitive medical profile columns.
--   4. Fix patient_documents storage policies so doctors can only read actively linked
--      patients' files or their own rx_docs uploads.
--   5. Remove overly permissive USING (true) policies on unused legacy clinical tables.

-- ============================================================================
-- 1. Tighten public.profiles RLS
-- ============================================================================
DROP POLICY IF EXISTS "Public profiles are viewable by everyone" ON public.profiles;
DROP POLICY IF EXISTS "Users can view own or actively linked profiles" ON public.profiles;

CREATE POLICY "Users can view own or actively linked profiles" ON public.profiles
  FOR SELECT TO authenticated
  USING (
    auth.uid() = id
    OR EXISTS (
      SELECT 1 FROM public.doctor_patient_links dpl
      WHERE dpl.status = 'active'
        AND (
          (dpl.doctor_id = auth.uid() AND dpl.patient_id = public.profiles.id)
          OR (dpl.patient_id = auth.uid() AND dpl.doctor_id = public.profiles.id)
        )
    )
    OR (
      role = 'doctor'
      AND EXISTS (
        SELECT 1 FROM public.prescriptions p
        WHERE p.doctor_id = public.profiles.id
          AND p.patient_id = auth.uid()
      )
    )
  );

DROP POLICY IF EXISTS "Users can insert their own profile" ON public.profiles;
CREATE POLICY "Users can insert their own profile" ON public.profiles
  FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = id);

DROP POLICY IF EXISTS "Users can update their own profile" ON public.profiles;
CREATE POLICY "Users can update their own profile" ON public.profiles
  FOR UPDATE TO authenticated
  USING (auth.uid() = id)
  WITH CHECK (auth.uid() = id);

-- ============================================================================
-- 2. Tighten public.doctor_patient_links RLS (prevent doctor self-activation)
-- ============================================================================
DROP POLICY IF EXISTS "Patients can create links (auto-active if initiating)" ON public.doctor_patient_links;
CREATE POLICY "Users can create valid doctor-patient links" ON public.doctor_patient_links
  FOR INSERT TO authenticated
  WITH CHECK (
    (auth.uid() = patient_id AND created_by = 'patient' AND status = 'active')
    OR (auth.uid() = doctor_id AND created_by = 'doctor' AND status = 'pending')
  );

DROP POLICY IF EXISTS "Users can update status of their links" ON public.doctor_patient_links;
CREATE POLICY "Patients can approve pending links" ON public.doctor_patient_links
  FOR UPDATE TO authenticated
  USING (auth.uid() = patient_id)
  WITH CHECK (auth.uid() = patient_id AND status = 'active');

-- ============================================================================
-- 3. Safe Directory RPCs (non-medical fields only)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.lookup_profile_by_public_id(
  p_public_id TEXT,
  p_role TEXT
)
RETURNS TABLE (
  id UUID,
  full_name TEXT,
  public_id TEXT,
  role TEXT,
  avatar_url TEXT,
  specialization TEXT,
  hospital_name TEXT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  IF p_role NOT IN ('doctor', 'patient') THEN
    RAISE EXCEPTION 'Invalid role';
  END IF;

  RETURN QUERY
  SELECT
    pr.id,
    pr.full_name,
    pr.public_id,
    pr.role,
    pr.avatar_url,
    CASE WHEN pr.role = 'doctor' THEN pr.specialization ELSE NULL END AS specialization,
    CASE WHEN pr.role = 'doctor' THEN pr.hospital_name ELSE NULL END AS hospital_name
  FROM public.profiles pr
  WHERE pr.role = p_role
    AND lower(pr.public_id) = lower(trim(p_public_id))
  LIMIT 1;
END;
$$;

REVOKE ALL ON FUNCTION public.lookup_profile_by_public_id(TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.lookup_profile_by_public_id(TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_my_links()
RETURNS TABLE (
  id UUID,
  doctor_id UUID,
  patient_id UUID,
  status TEXT,
  created_by TEXT,
  created_at TIMESTAMPTZ,
  doctor_full_name TEXT,
  doctor_public_id TEXT,
  doctor_avatar_url TEXT,
  doctor_specialization TEXT,
  doctor_hospital_name TEXT,
  patient_full_name TEXT,
  patient_public_id TEXT,
  patient_avatar_url TEXT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  RETURN QUERY
  SELECT
    dpl.id,
    dpl.doctor_id,
    dpl.patient_id,
    dpl.status,
    dpl.created_by,
    dpl.created_at,
    doc.full_name AS doctor_full_name,
    doc.public_id AS doctor_public_id,
    doc.avatar_url AS doctor_avatar_url,
    doc.specialization AS doctor_specialization,
    doc.hospital_name AS doctor_hospital_name,
    pat.full_name AS patient_full_name,
    pat.public_id AS patient_public_id,
    pat.avatar_url AS patient_avatar_url
  FROM public.doctor_patient_links dpl
  JOIN public.profiles doc ON doc.id = dpl.doctor_id
  JOIN public.profiles pat ON pat.id = dpl.patient_id
  WHERE dpl.doctor_id = auth.uid() OR dpl.patient_id = auth.uid()
  ORDER BY dpl.created_at DESC;
END;
$$;

REVOKE ALL ON FUNCTION public.get_my_links() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_links() TO authenticated;

-- ============================================================================
-- 4. Tighten storage.objects policies on patient_documents
-- ============================================================================
DROP POLICY IF EXISTS "Doctors can view patient documents" ON storage.objects;
DROP POLICY IF EXISTS "Doctors can view own prescription documents" ON storage.objects;
DROP POLICY IF EXISTS "Doctors can upload prescription docs" ON storage.objects;

CREATE POLICY "Doctors can view own prescription documents" ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id = 'patient_documents'
    AND (storage.foldername(name))[1] = 'rx_docs'
    AND EXISTS (
      SELECT 1 FROM public.prescriptions p
      WHERE p.id::text = (storage.foldername(name))[2]
        AND p.doctor_id = auth.uid()
    )
  );

CREATE POLICY "Doctors can upload prescription docs" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'patient_documents'
    AND (storage.foldername(name))[1] = 'rx_docs'
    AND EXISTS (
      SELECT 1 FROM public.prescriptions p
      WHERE p.id::text = (storage.foldername(name))[2]
        AND p.doctor_id = auth.uid()
    )
  );

-- ============================================================================
-- 5. Remove permissive USING (true) policies on unused legacy clinical tables
-- ============================================================================
DROP POLICY IF EXISTS "Authenticated users can manage patients" ON public.patients;
DROP POLICY IF EXISTS "Authenticated users can manage encounters" ON public.encounters;
DROP POLICY IF EXISTS "Authenticated users can manage consents" ON public.consents;
DROP POLICY IF EXISTS "Authenticated users can manage clinical_sessions" ON public.clinical_sessions;
DROP POLICY IF EXISTS "Authenticated users can manage history_responses" ON public.history_responses;
DROP POLICY IF EXISTS "Authenticated users can manage clinical_histories" ON public.clinical_histories;
DROP POLICY IF EXISTS "Authenticated users can manage medical_documents" ON public.medical_documents;
DROP POLICY IF EXISTS "Authenticated users can manage document_extractions" ON public.document_extractions;
DROP POLICY IF EXISTS "Authenticated users can manage red_flags" ON public.red_flags;
DROP POLICY IF EXISTS "Authenticated users can manage clinical_summaries" ON public.clinical_summaries;
DROP POLICY IF EXISTS "Authenticated users can manage doctor_reviews" ON public.doctor_reviews;
