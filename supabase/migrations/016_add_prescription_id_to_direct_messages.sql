-- Migration: 016_add_prescription_id_to_direct_messages
-- Purpose: Isolate chat threads per prescription (keeping general Care Chat messages at prescription_id IS NULL)

ALTER TABLE public.direct_messages
ADD COLUMN IF NOT EXISTS prescription_id UUID REFERENCES public.prescriptions(id) ON DELETE CASCADE;

CREATE INDEX IF NOT EXISTS idx_direct_messages_link_rx_created
ON public.direct_messages (link_id, prescription_id, created_at);

DROP POLICY IF EXISTS "Users can send direct messages" ON public.direct_messages;
CREATE POLICY "Users can send direct messages" ON public.direct_messages
  FOR INSERT TO authenticated
  WITH CHECK (
    auth.uid() = sender_id
    AND EXISTS (
      SELECT 1 FROM public.doctor_patient_links dpl
      WHERE dpl.id = public.direct_messages.link_id
        AND (dpl.doctor_id = auth.uid() OR dpl.patient_id = auth.uid())
        AND (
          public.direct_messages.prescription_id IS NULL
          OR EXISTS (
            SELECT 1 FROM public.prescriptions p
            WHERE p.id = public.direct_messages.prescription_id
              AND p.doctor_id = dpl.doctor_id
              AND p.patient_id = dpl.patient_id
          )
        )
    )
  );
