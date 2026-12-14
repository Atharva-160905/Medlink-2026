-- Migration: 008_add_updated_at
-- Purpose: Add updated_at column to profiles table to fix save error

ALTER TABLE public.profiles
ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ DEFAULT NOW();
