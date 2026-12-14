-- Migration: 013_fix_security_advisories
-- Purpose: Enable RLS on all exposed tables and secure trigger functions

-- 1. Enable RLS on all flagged public tables
ALTER TABLE public.patients ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.encounters ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.consents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.clinical_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.history_responses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.clinical_histories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.medical_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.document_extractions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.red_flags ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.clinical_summaries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.doctor_reviews ENABLE ROW LEVEL SECURITY;

-- 2. Add authenticated user policies so valid app users can access them
DROP POLICY IF EXISTS "Authenticated users can manage patients" ON public.patients;
CREATE POLICY "Authenticated users can manage patients" ON public.patients FOR ALL TO authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Authenticated users can manage encounters" ON public.encounters;
CREATE POLICY "Authenticated users can manage encounters" ON public.encounters FOR ALL TO authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Authenticated users can manage consents" ON public.consents;
CREATE POLICY "Authenticated users can manage consents" ON public.consents FOR ALL TO authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Authenticated users can manage clinical_sessions" ON public.clinical_sessions;
CREATE POLICY "Authenticated users can manage clinical_sessions" ON public.clinical_sessions FOR ALL TO authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Authenticated users can manage history_responses" ON public.history_responses;
CREATE POLICY "Authenticated users can manage history_responses" ON public.history_responses FOR ALL TO authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Authenticated users can manage clinical_histories" ON public.clinical_histories;
CREATE POLICY "Authenticated users can manage clinical_histories" ON public.clinical_histories FOR ALL TO authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Authenticated users can manage medical_documents" ON public.medical_documents;
CREATE POLICY "Authenticated users can manage medical_documents" ON public.medical_documents FOR ALL TO authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Authenticated users can manage document_extractions" ON public.document_extractions;
CREATE POLICY "Authenticated users can manage document_extractions" ON public.document_extractions FOR ALL TO authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Authenticated users can manage red_flags" ON public.red_flags;
CREATE POLICY "Authenticated users can manage red_flags" ON public.red_flags FOR ALL TO authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Authenticated users can manage clinical_summaries" ON public.clinical_summaries;
CREATE POLICY "Authenticated users can manage clinical_summaries" ON public.clinical_summaries FOR ALL TO authenticated USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Authenticated users can manage doctor_reviews" ON public.doctor_reviews;
CREATE POLICY "Authenticated users can manage doctor_reviews" ON public.doctor_reviews FOR ALL TO authenticated USING (true) WITH CHECK (true);

-- 3. Fix mutable search_path and direct public execution of trigger functions
ALTER FUNCTION public.handle_new_user() SET search_path = public, auth;
REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM anon, authenticated;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'auto_confirm_user') THEN
        ALTER FUNCTION public.auto_confirm_user() SET search_path = public, auth;
        REVOKE EXECUTE ON FUNCTION public.auto_confirm_user() FROM anon, authenticated;
    END IF;
END $$;
