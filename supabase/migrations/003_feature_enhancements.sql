-- Migration: 003_feature_enhancements
-- Purpose: Add prescription documents and messaging capabilities

-- Table for doctor-uploaded documents attached to prescriptions
CREATE TABLE public.prescription_documents (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    prescription_id UUID REFERENCES public.prescriptions(id) ON DELETE CASCADE NOT NULL,
    doctor_id UUID REFERENCES public.profiles(id) NOT NULL,
    filename TEXT NOT NULL,
    storage_path TEXT NOT NULL,
    file_type TEXT,
    uploaded_at TIMESTAMPTZ DEFAULT NOW()
);

ALTER TABLE public.prescription_documents ENABLE ROW LEVEL SECURITY;

-- Doctors can insert documents for their own prescriptions
CREATE POLICY "Doctors can upload prescription documents" ON public.prescription_documents
    FOR INSERT WITH CHECK (auth.uid() = doctor_id);

-- Doctors can delete their own prescription documents
CREATE POLICY "Doctors can delete their prescription documents" ON public.prescription_documents
    FOR DELETE USING (auth.uid() = doctor_id);

-- Both doctor and patient can view prescription documents
CREATE POLICY "View prescription documents if involved" ON public.prescription_documents
    FOR SELECT USING (
        auth.uid() = doctor_id OR
        EXISTS (
            SELECT 1 FROM public.prescriptions p
            WHERE p.id = prescription_id
            AND p.patient_id = auth.uid()
        )
    );

-- Table for prescription messaging/chat
CREATE TABLE public.prescription_messages (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    prescription_id UUID REFERENCES public.prescriptions(id) ON DELETE CASCADE NOT NULL,
    sender_id UUID REFERENCES public.profiles(id) NOT NULL,
    message_text TEXT NOT NULL,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

ALTER TABLE public.prescription_messages ENABLE ROW LEVEL SECURITY;

-- Users can send messages if they're the doctor or patient of the prescription
CREATE POLICY "Send messages on own prescriptions" ON public.prescription_messages
    FOR INSERT WITH CHECK (
        EXISTS (
            SELECT 1 FROM public.prescriptions p
            WHERE p.id = prescription_id
            AND (p.doctor_id = auth.uid() OR p.patient_id = auth.uid())
        )
    );

-- Users can view messages for prescriptions they're involved in
CREATE POLICY "View prescription messages if involved" ON public.prescription_messages
    FOR SELECT USING (
        EXISTS (
            SELECT 1 FROM public.prescriptions p
            WHERE p.id = prescription_id
            AND (p.doctor_id = auth.uid() OR p.patient_id = auth.uid())
        )
    );

-- Add delete policy for patient documents (allow patients to delete their own)
-- This complements the existing "FOR ALL" policy
CREATE POLICY "Patients can delete their documents" ON public.documents
    FOR DELETE USING (auth.uid() = patient_id);
