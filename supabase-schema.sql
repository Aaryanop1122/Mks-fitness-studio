-- MK's Fitness Studio — Supabase Schema & RLS Setup (Idempotent / Safe)
-- Run this in Supabase SQL Editor for project: efpcyesttbvmmflouhxt
-- Uses CREATE TABLE IF NOT EXISTS so existing production data is never dropped.

-- 1. Authorized owners
CREATE TABLE IF NOT EXISTS public.owners (
  email TEXT PRIMARY KEY,
  name TEXT DEFAULT 'Owner',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Seed primary owner (safe if already exists)
INSERT INTO public.owners (email, name)
VALUES ('aryandharasurkar2@gmail.com', 'Primary Owner')
ON CONFLICT (email) DO NOTHING;

-- Helper function: is the signed-in user an authorized owner?
CREATE OR REPLACE FUNCTION public.is_studio_owner()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.owners
    WHERE lower(email) = lower(coalesce(auth.jwt() ->> 'email', ''))
  );
$$;

-- 2. Memberships
CREATE TABLE IF NOT EXISTS public.memberships (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  reference_code TEXT NOT NULL,
  full_name TEXT NOT NULL,
  phone TEXT NOT NULL,
  email TEXT NOT NULL,
  age INT NOT NULL CHECK (age >= 14 AND age <= 85),
  address TEXT NOT NULL,
  plan_id TEXT NOT NULL CHECK (plan_id IN ('1m','3m','6m','12m')),
  plan_name TEXT NOT NULL,
  amount_inr INT NOT NULL,
  batch_id TEXT NOT NULL,
  batch_label TEXT NOT NULL,
  start_date DATE NOT NULL,
  end_date DATE NOT NULL,
  consent_accepted BOOLEAN NOT NULL DEFAULT true,
  status TEXT NOT NULL DEFAULT 'pending_verification'
    CHECK (status IN ('pending_verification','active','rejected','cancelled','expired')),
  verified_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 3. Studio Updates (publicly readable, owner-managed)
CREATE TABLE IF NOT EXISTS public.studio_updates (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tag TEXT DEFAULT 'Update',
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  created_by TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 4. Trips (open trips publicly readable, owner-managed)
CREATE TABLE IF NOT EXISTS public.trips (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title TEXT NOT NULL,
  destination TEXT NOT NULL,
  description TEXT NOT NULL,
  trip_date DATE NOT NULL,
  start_location TEXT NOT NULL,
  fee_inr INT NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open','closed')),
  created_by TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 5. Trip Registrations (pay at starting spot)
CREATE TABLE IF NOT EXISTS public.trip_registrations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_id UUID NOT NULL REFERENCES public.trips(id) ON DELETE CASCADE,
  user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  full_name TEXT NOT NULL,
  phone TEXT NOT NULL,
  email TEXT NOT NULL,
  notes TEXT,
  payment_status TEXT NOT NULL DEFAULT 'pay_at_spot',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (trip_id, phone)
);

-- Enable Row Level Security (RLS) on all tables
ALTER TABLE public.owners ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.memberships ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.studio_updates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.trips ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.trip_registrations ENABLE ROW LEVEL SECURITY;

-- Policies: owners
DROP POLICY IF EXISTS "owners_read_owner" ON public.owners;
CREATE POLICY "owners_read_owner" ON public.owners FOR SELECT USING (public.is_studio_owner());
DROP POLICY IF EXISTS "owners_insert_owner" ON public.owners;
CREATE POLICY "owners_insert_owner" ON public.owners FOR INSERT WITH CHECK (public.is_studio_owner());
DROP POLICY IF EXISTS "owners_delete_owner" ON public.owners;
CREATE POLICY "owners_delete_owner" ON public.owners FOR DELETE USING (public.is_studio_owner());

-- Policies: memberships
DROP POLICY IF EXISTS "memberships_insert_public" ON public.memberships;
CREATE POLICY "memberships_insert_public" ON public.memberships FOR INSERT WITH CHECK (true);
DROP POLICY IF EXISTS "memberships_select_own_or_owner" ON public.memberships;
CREATE POLICY "memberships_select_own_or_owner" ON public.memberships
  FOR SELECT USING (public.is_studio_owner() OR (auth.uid() IS NOT NULL AND user_id = auth.uid()));
DROP POLICY IF EXISTS "memberships_update_owner" ON public.memberships;
CREATE POLICY "memberships_update_owner" ON public.memberships FOR UPDATE USING (public.is_studio_owner());
DROP POLICY IF EXISTS "memberships_delete_owner" ON public.memberships;
CREATE POLICY "memberships_delete_owner" ON public.memberships FOR DELETE USING (public.is_studio_owner());

-- Policies: studio_updates
DROP POLICY IF EXISTS "updates_select_public" ON public.studio_updates;
CREATE POLICY "updates_select_public" ON public.studio_updates FOR SELECT USING (true);
DROP POLICY IF EXISTS "updates_write_owner" ON public.studio_updates;
CREATE POLICY "updates_write_owner" ON public.studio_updates FOR ALL USING (public.is_studio_owner()) WITH CHECK (public.is_studio_owner());

-- Policies: trips
DROP POLICY IF EXISTS "trips_select_public" ON public.trips;
CREATE POLICY "trips_select_public" ON public.trips FOR SELECT USING (status = 'open' OR public.is_studio_owner());
DROP POLICY IF EXISTS "trips_write_owner" ON public.trips;
CREATE POLICY "trips_write_owner" ON public.trips FOR ALL USING (public.is_studio_owner()) WITH CHECK (public.is_studio_owner());

-- Policies: trip_registrations
DROP POLICY IF EXISTS "trip_regs_insert_public" ON public.trip_registrations;
CREATE POLICY "trip_regs_insert_public" ON public.trip_registrations FOR INSERT WITH CHECK (true);
DROP POLICY IF EXISTS "trip_regs_select_own_or_owner" ON public.trip_registrations;
CREATE POLICY "trip_regs_select_own_or_owner" ON public.trip_registrations
  FOR SELECT USING (public.is_studio_owner() OR (auth.uid() IS NOT NULL AND user_id = auth.uid()));
