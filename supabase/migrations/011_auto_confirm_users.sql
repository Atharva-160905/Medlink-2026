-- Migration: 011_auto_confirm_users
-- Purpose: Automatically confirm new users to bypass email verification in dev

CREATE OR REPLACE FUNCTION public.auto_confirm_user() 
RETURNS TRIGGER AS $$
BEGIN
  NEW.email_confirmed_at = NOW();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Trigger must be BEFORE INSERT to modify the row before it's saved
CREATE OR REPLACE TRIGGER on_auth_user_created_auto_confirm
  BEFORE INSERT ON auth.users
  FOR EACH ROW EXECUTE PROCEDURE public.auto_confirm_user();
