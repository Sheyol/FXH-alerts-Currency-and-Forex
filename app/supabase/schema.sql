-- FXH Forex & Crypto Alerts — Supabase PostgreSQL Schema (100% Free Tier)

CREATE TABLE IF NOT EXISTS public.profiles (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  username TEXT UNIQUE NOT NULL,
  avatar_index INT DEFAULT 0,
  trader_type TEXT DEFAULT 'retail',
  alert_mode TEXT DEFAULT 'simple',
  fcm_token TEXT,
  is_pro BOOLEAN DEFAULT FALSE,
  pro_expires_at TIMESTAMPTZ,
  points INT DEFAULT 0,
  referral_code TEXT UNIQUE,
  referred_by TEXT,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.user_alerts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  symbol TEXT NOT NULL,                  -- e.g. 'frxXAUUSD', 'frxEURUSD', 'BTCUSDT'
  target_price NUMERIC NOT NULL,
  alert_type TEXT NOT NULL,              -- 'ABOVE', 'BELOW', 'EQUALS'
  alert_note TEXT DEFAULT '',
  sound_key TEXT DEFAULT 'default',      -- 'major_fx', 'metals', 'crypto_majors', 'boom_alert', 'volatility_alert', 'step_alert', 'silent'
  status TEXT DEFAULT 'active',          -- 'active', 'paused', 'triggered', 'dismissed', 'cancelled'
  fcm_token TEXT,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  triggered_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_user_alerts_status_symbol ON public.user_alerts(status, symbol);
CREATE INDEX IF NOT EXISTS idx_user_alerts_user_id ON public.user_alerts(user_id);

CREATE TABLE IF NOT EXISTS public.fxh_points_ledger (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  points_delta INT NOT NULL,
  reason TEXT NOT NULL,
  reference_id TEXT,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.security_events (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  event_type TEXT NOT NULL,
  ip_address TEXT,
  details JSONB DEFAULT '{}'::jsonb,
  reviewed BOOLEAN DEFAULT FALSE,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.app_settings (
  id INT PRIMARY KEY DEFAULT 1,
  minimum_version TEXT DEFAULT '1.0.0',
  latest_version TEXT DEFAULT '1.0.0',
  update_url TEXT DEFAULT 'https://fxhalerts.com'
);

INSERT INTO public.app_settings (id, minimum_version, latest_version, update_url)
VALUES (1, '1.0.0', '1.0.0', 'https://fxhalerts.com')
ON CONFLICT (id) DO NOTHING;

-- Row Level Security (RLS) Policies
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_alerts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.fxh_points_ledger ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.app_settings ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Profiles are readable by authenticated users" ON public.profiles
  FOR SELECT USING (true);

CREATE POLICY "Users can insert own profile" ON public.profiles
  FOR INSERT WITH CHECK (auth.uid() = id);

CREATE POLICY "Users can update own profile" ON public.profiles
  FOR UPDATE USING (auth.uid() = id);

CREATE POLICY "Users can CRUD own alerts" ON public.user_alerts
  FOR ALL USING (auth.uid() = user_id);

CREATE POLICY "App settings readable by everyone" ON public.app_settings
  FOR SELECT USING (true);
