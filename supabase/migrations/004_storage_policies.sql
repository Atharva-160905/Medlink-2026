-- Migration: 004_storage_policies
-- Purpose: Allow doctors to upload to patient_documents bucket

-- Ensure RLS is enabled on storage.objects (it usually is by default, but good to be safe if we were managing it)
-- Note: modifying storage.objects usually requires superuser or specific setup. 
-- Assuming we can run this via the tool.

-- Allow doctors to upload (INSERT) files to 'patient_documents' bucket
-- They need to upload to 'rx_docs/*' path as per frontend logic
CREATE POLICY "Doctors can upload prescription docs" ON storage.objects
    FOR INSERT WITH CHECK (
        bucket_id = 'patient_documents' AND
        auth.role() = 'authenticated' AND
        (EXISTS (
            SELECT 1 FROM public.profiles
            WHERE id = auth.uid() AND role = 'doctor'
        ))
    );

-- Allow doctors to reading files is likely already covered if they have signed URLs, 
-- but 'createSignedUrl' checks SELECT permissions.
-- Doctors need to view patient docs and their own uploads.
CREATE POLICY "Doctors can view patient documents" ON storage.objects
    FOR SELECT USING (
        bucket_id = 'patient_documents' AND
        auth.role() = 'authenticated' AND
        (EXISTS (
            SELECT 1 FROM public.profiles
            WHERE id = auth.uid() AND role = 'doctor'
        ))
    );

-- Doctors can delete their own uploads
CREATE POLICY "Doctors can delete their uploads" ON storage.objects
    FOR DELETE USING (
        bucket_id = 'patient_documents' AND
        auth.uid() = owner
    );
