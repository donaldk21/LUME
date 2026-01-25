-- MVP schema for the map pin app.
-- Run this in Supabase SQL editor (or via psql) after enabling auth.

-- Extensions
create extension if not exists "uuid-ossp";
create extension if not exists "pgcrypto";
create extension if not exists postgis;

-- Profiles table (public user data)
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  avatar_url text,
  created_at timestamptz not null default now()
);

-- Pins table (map pins)
create table if not exists public.pins (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  -- Store as geography point for distance queries.
  location geography(point, 4326) not null,
  caption text not null,
  category text not null,
  photo_url text not null,
  created_at timestamptz not null default now()
);

create index if not exists pins_location_gix on public.pins using gist (location);
create index if not exists pins_user_id_idx on public.pins (user_id);

-- Row Level Security
alter table public.profiles enable row level security;
alter table public.pins enable row level security;

-- Profiles policies
create policy "Profiles are viewable by everyone"
  on public.profiles
  for select
  using (true);

create policy "Users can insert their profile"
  on public.profiles
  for insert
  with check (auth.uid() = id);

create policy "Users can update their profile"
  on public.profiles
  for update
  using (auth.uid() = id);

-- Pins policies
create policy "Pins are viewable by everyone"
  on public.pins
  for select
  using (true);

create policy "Users can create their own pins"
  on public.pins
  for insert
  with check (auth.uid() = user_id);

create policy "Users can update their own pins"
  on public.pins
  for update
  using (auth.uid() = user_id);

create policy "Users can delete their own pins"
  on public.pins
  for delete
  using (auth.uid() = user_id);
