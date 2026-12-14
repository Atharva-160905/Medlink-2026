-- Migration: 012_allow_delete_links
-- Purpose: Allow patients and doctors to delete their connection links

CREATE POLICY "Users can delete their own links" ON public.doctor_patient_links
    FOR DELETE USING (auth.uid() = patient_id OR auth.uid() = doctor_id);
