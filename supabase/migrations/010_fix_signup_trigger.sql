-- Migration: 010_fix_signup_trigger
-- Purpose: Make handle_new_user more robust with default values to prevent 400 errors

CREATE OR REPLACE FUNCTION public.handle_new_user() 
RETURNS TRIGGER AS $$
BEGIN
  INSERT INTO public.profiles (id, role, full_name, public_id)
  VALUES (
    new.id,
    -- Default to 'patient' if role is missing or invalid
    CASE 
      WHEN new.raw_user_meta_data->>'role' IN ('doctor', 'patient') THEN new.raw_user_meta_data->>'role'
      ELSE 'patient'
    END,
    -- Default to empty string if name is missing
    COALESCE(new.raw_user_meta_data->>'full_name', ''),
    -- Generate reliable public_id
    substring(md5(random()::text) from 0 for 9)
  );
  RETURN new;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;
