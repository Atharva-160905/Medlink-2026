-- Initial Schema Migration
-- Applied via MCP

-- Create Profiles Table
CREATE TABLE public.profiles (
    id UUID REFERENCES auth.users(id) ON DELETE CASCADE PRIMARY KEY,
    role TEXT NOT NULL CHECK (role IN ('patient', 'doctor')),
    public_id TEXT UNIQUE NOT NULL DEFAULT substring(md5(random()::text) from 0 for 9),
    full_name TEXT,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Public profiles are viewable by everyone" ON public.profiles FOR SELECT USING (true);
CREATE POLICY "Users can insert their own profile" ON public.profiles FOR INSERT WITH CHECK (auth.uid() = id);
CREATE POLICY "Users can update their own profile" ON public.profiles FOR UPDATE USING (auth.uid() = id);

-- Create Doctor-Patient Links Table
CREATE TABLE public.doctor_patient_links (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    doctor_id UUID REFERENCES public.profiles(id) NOT NULL,
    patient_id UUID REFERENCES public.profiles(id) NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'active')),
    created_by TEXT NOT NULL CHECK (created_by IN ('doctor', 'patient')),
    created_at TIMESTAMPTZ DEFAULT NOW(),
    UNIQUE(doctor_id, patient_id)
);

ALTER TABLE public.doctor_patient_links ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can see links involving themselves" ON public.doctor_patient_links 
    FOR SELECT USING (auth.uid() = doctor_id OR auth.uid() = patient_id);

CREATE POLICY "Patients can create links (auto-active if initiating)" ON public.doctor_patient_links 
    FOR INSERT WITH CHECK (
        (auth.uid() = patient_id AND created_by = 'patient') OR 
        (auth.uid() = doctor_id AND created_by = 'doctor')
    );

CREATE POLICY "Users can update status of their links" ON public.doctor_patient_links 
    FOR UPDATE USING (auth.uid() = patient_id OR auth.uid() = doctor_id);

-- Create Documents Table
CREATE TABLE public.documents (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    patient_id UUID REFERENCES public.profiles(id) NOT NULL,
    filename TEXT NOT NULL,
    storage_path TEXT NOT NULL,
    file_type TEXT,
    uploaded_at TIMESTAMPTZ DEFAULT NOW()
);

ALTER TABLE public.documents ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Patients can CRUD their own documents" ON public.documents 
    FOR ALL USING (auth.uid() = patient_id);

CREATE POLICY "Doctors can view linked patients' documents" ON public.documents 
    FOR SELECT USING (
        EXISTS (
            SELECT 1 FROM public.doctor_patient_links dpl
            WHERE dpl.doctor_id = auth.uid()
            AND dpl.patient_id = public.documents.patient_id
            AND dpl.status = 'active'
        )
    );

-- Create Prescriptions Table
CREATE TABLE public.prescriptions (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    doctor_id UUID REFERENCES public.profiles(id) NOT NULL,
    patient_id UUID REFERENCES public.profiles(id) NOT NULL,
    medication_text TEXT NOT NULL,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

ALTER TABLE public.prescriptions ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Doctors can insert prescriptions for linked patients" ON public.prescriptions 
    FOR INSERT WITH CHECK (
        auth.uid() = doctor_id AND 
        EXISTS (
            SELECT 1 FROM public.doctor_patient_links dpl
            WHERE dpl.doctor_id = auth.uid()
            AND dpl.patient_id = public.prescriptions.patient_id
            AND dpl.status = 'active'
        )
    );

CREATE POLICY "Doctors can view/edit their own prescriptions" ON public.prescriptions 
    FOR ALL USING (auth.uid() = doctor_id);

CREATE POLICY "Patients can view their prescriptions" ON public.prescriptions 
    FOR SELECT USING (auth.uid() = patient_id);
