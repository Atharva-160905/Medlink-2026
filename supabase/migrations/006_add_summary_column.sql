-- Add summary column to store AI summaries
ALTER TABLE public.documents 
ADD COLUMN IF NOT EXISTS summary TEXT;
