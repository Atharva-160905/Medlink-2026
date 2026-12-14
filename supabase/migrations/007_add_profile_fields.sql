-- Migration: 007_add_profile_fields
-- Purpose: Add detail fields for Patient and Doctor profiles

ALTER TABLE public.profiles
ADD COLUMN IF NOT EXISTS age INTEGER,
ADD COLUMN IF NOT EXISTS sex TEXT CHECK (sex IN ('Male', 'Female', 'Other', 'Prefer not to say')),
ADD COLUMN IF NOT EXISTS allergies TEXT,
ADD COLUMN IF NOT EXISTS medical_conditions TEXT,
ADD COLUMN IF NOT EXISTS emergency_notes TEXT,
ADD COLUMN IF NOT EXISTS specialization TEXT,
ADD COLUMN IF NOT EXISTS medical_license_id TEXT,
ADD COLUMN IF NOT EXISTS hospital_name TEXT;

-- Comment on columns for clarity
COMMENT ON COLUMN public.profiles.age IS 'Patient: Age in years';
COMMENT ON COLUMN public.profiles.medical_conditions IS 'Patient: Self-reported existing conditions';
COMMENT ON COLUMN public.profiles.medical_license_id IS 'Doctor: Registration/License Number';
