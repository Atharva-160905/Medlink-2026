-- Unified Chat Schema (Direct Messages)

CREATE TABLE public.direct_messages (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    link_id UUID REFERENCES public.doctor_patient_links(id) ON DELETE CASCADE NOT NULL,
    sender_id UUID REFERENCES public.profiles(id) NOT NULL,
    message_text TEXT NOT NULL,
    is_read BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

ALTER TABLE public.direct_messages ENABLE ROW LEVEL SECURITY;

-- Policy: Users can view messages for links they belong to
CREATE POLICY "Users can view their direct messages" ON public.direct_messages
    FOR SELECT USING (
        EXISTS (
            SELECT 1 FROM public.doctor_patient_links dpl
            WHERE dpl.id = public.direct_messages.link_id
            AND (dpl.doctor_id = auth.uid() OR dpl.patient_id = auth.uid())
        )
    );

-- Policy: Users can insert messages if they are the sender and part of the link
CREATE POLICY "Users can send direct messages" ON public.direct_messages
    FOR INSERT WITH CHECK (
        auth.uid() = sender_id AND
        EXISTS (
            SELECT 1 FROM public.doctor_patient_links dpl
            WHERE dpl.id = link_id
            AND (dpl.doctor_id = auth.uid() OR dpl.patient_id = auth.uid())
        )
    );
