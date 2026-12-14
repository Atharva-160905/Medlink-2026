-- Migration: 009_enhance_documents
-- Purpose: Add title, type, and description to documents table for rich metadata

ALTER TABLE public.documents
ADD COLUMN IF NOT EXISTS title TEXT,
ADD COLUMN IF NOT EXISTS type TEXT CHECK (type IN ('Prescription', 'Lab Result', 'Diagnosis', 'Treatment', 'Vaccination', 'Other')),
ADD COLUMN IF NOT EXISTS description TEXT;
