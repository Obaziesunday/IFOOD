-- Check My Allergies v2: dish knowledge, user allergies and a log of every scan.

create or replace function public.lower_all(a text[]) returns text[] language sql immutable as $$
  select coalesce(array_agg(lower(x)), '{}') from unnest(a) x $$;
create or replace function public.touch_updated_at() returns trigger language plpgsql as $$
begin new.updated_at := now(); if tg_op = 'UPDATE' then new.user_id := old.user_id; new.created_at := old.created_at; end if; return new; end $$;

create table if not exists public.dish_ingredients (
  id bigint generated always as identity primary key,
  dish_name text not null unique,
  aliases text[] not null default '{}',
  country text,
  ingredients text[] not null,
  common_allergens text[] not null default '{}',
  hidden_allergens text[] not null default '{}',
  visual_traits text,
  search_names text[] generated always as (array_prepend(lower(dish_name), coalesce(public.lower_all(aliases), '{}'))) stored
);
create index if not exists dish_ingredients_search on public.dish_ingredients using gin (search_names);
alter table public.dish_ingredients enable row level security;
drop policy if exists dish_ingredients_read on public.dish_ingredients;
create policy dish_ingredients_read on public.dish_ingredients for select using (true);
grant select on public.dish_ingredients to anon, authenticated;

create table if not exists public.user_allergies (
  user_id uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  allergens text[] not null default '{}',
  custom text[] not null default '{}',
  severity text not null default 'severe',
  updated_at timestamptz not null default now()
);
alter table public.user_allergies enable row level security;
drop policy if exists user_allergies_own on public.user_allergies;
create policy user_allergies_own on public.user_allergies for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
grant select, insert, update, delete on public.user_allergies to authenticated;

create table if not exists public.allergy_scans (
  id text primary key,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  photo_url text,
  stage1_guess text,
  stage1_confidence int,
  stage1_clues jsonb,
  stage1_alternatives text[],
  user_provided_name text,
  stage2_confidence int,
  name_match int,
  visual_match int,
  ingredient_match int,
  final_dish text,
  final_ingredients text[],
  removed_ingredients text[],
  allergens_found text[],
  possible_allergens text[],
  result text not null default 'in_progress', -- in_progress | safe | unsafe | check | cancelled
  source text,                                -- ai | device
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.allergy_scans enable row level security;
drop policy if exists allergy_scans_own on public.allergy_scans;
create policy allergy_scans_own on public.allergy_scans for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
grant select, insert, update on public.allergy_scans to authenticated;
drop trigger if exists allergy_scans_touch on public.allergy_scans;
create trigger allergy_scans_touch before update on public.allergy_scans for each row execute function public.touch_updated_at();

-- Scan photos: private, each user's own folder.
insert into storage.buckets (id, name, public) values ('scan-photos', 'scan-photos', false) on conflict (id) do nothing;
drop policy if exists scan_photos_own_write on storage.objects;
create policy scan_photos_own_write on storage.objects for insert to authenticated
  with check (bucket_id = 'scan-photos' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists scan_photos_own_read on storage.objects;
create policy scan_photos_own_read on storage.objects for select to authenticated
  using (bucket_id = 'scan-photos' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists scan_photos_own_update on storage.objects;
create policy scan_photos_own_update on storage.objects for update to authenticated
  using (bucket_id = 'scan-photos' and (storage.foldername(name))[1] = auth.uid()::text);

-- v2: AI-generated ingredient lists are saved for next time (source = 'ai').
alter table public.dish_ingredients add column if not exists source text not null default 'ifood';
alter table public.dish_ingredients add column if not exists created_at timestamptz not null default now();
grant select, insert, update on public.dish_ingredients to service_role;
grant select, insert, update on public.allergy_scans, public.user_allergies to service_role;
