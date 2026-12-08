-- Droppify: én rad per Spotify-konto, hele oppsett-pakken i data (jsonb).
create table if not exists public.droppify_setups (
  spotify_user_id text primary key,
  data            jsonb       not null,
  updated_at      timestamptz not null default now()
);

-- Lås tabellen helt: RLS på, ingen policies.
-- Kun Edge Function (service-role) som omgår RLS får lese/skrive.
alter table public.droppify_setups enable row level security;
