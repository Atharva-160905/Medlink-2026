-- Migration: 005_patient_storage_policy
-- Purpose: Allow patients to view prescription documents in 'rx_docs' folder

-- Policy for Patients to view documents linked to their prescriptions
-- Path structure: rx_docs/<prescription_id>/<filename>
-- We need to check if auth.uid() is the patient_id of the prescription

CREATE POLICY "Patients can view prescription documents" ON storage.objects
    FOR SELECT USING (
        bucket_id = 'patient_documents' AND
        (storage.foldername(name))[1] = 'rx_docs' AND
        EXISTS (
            SELECT 1 FROM public.prescriptions p
            WHERE p.id::text = (storage.foldername(name))[2]
            AND p.patient_id = auth.uid()
        )
    );
