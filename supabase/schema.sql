-- IFOOD backend on Supabase. One document table (collection + id + jsonb data) so the app's
-- existing data model carries over unchanged; Row Level Security decides who may read/write what.
create table if not exists public.docs (
  collection text not null,
  id text not null,
  owner_id uuid default auth.uid(),
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (collection, id)
);
create index if not exists docs_owner on public.docs (collection, owner_id, updated_at desc);
create index if not exists docs_country on public.docs (collection, (data->>'countryId'), (data->>'privacy'), updated_at desc);
create index if not exists docs_city on public.docs (collection, (data->>'cityKey'), (data->>'name'));
create index if not exists docs_store on public.docs (collection, (data->>'storeId'));

create or replace function public.docs_touch() returns trigger language plpgsql as $$
begin new.updated_at := now(); if tg_op = 'UPDATE' then new.owner_id := old.owner_id; new.created_at := old.created_at; end if; return new; end $$;
drop trigger if exists docs_touch on public.docs;
create trigger docs_touch before insert or update on public.docs for each row execute function public.docs_touch();

alter table public.docs enable row level security;

-- Which collections are public to read, owned by one user, or write-only inboxes.
create or replace function public.docs_public_read(c text) returns boolean language sql immutable as $$
  select c in ('store_inventory','recipe_truth_scores') $$;
create or replace function public.docs_inbox(c text) returns boolean language sql immutable as $$
  select c in ('submitted_recipes','requested_dishes','suggested_videos','confirmations','fridge_scans','cook_sessions','stores') $$;
create or replace function public.docs_owned(c text) returns boolean language sql immutable as $$
  select c in ('users','plans','pantry_inventory','taste_profiles','taste_passport','family_recipes','voice_captures',
               'recipe_versions','recipe_match_scores','cook_sessions','fridge_scans') $$;

drop policy if exists docs_read on public.docs;
create policy docs_read on public.docs for select using (
  public.docs_public_read(collection)
  or (collection = 'family_recipes' and data->>'privacy' = 'community')
  or (owner_id = auth.uid())
);
-- Shops: everyone sees approved ones; a shop someone adds stays visible only to them until reviewed.
drop policy if exists docs_read_live_stores on public.docs;
create policy docs_read_live_stores on public.docs for select using (collection = 'stores' and data->>'status' = 'live');
drop policy if exists docs_insert on public.docs;
create policy docs_insert on public.docs for insert to authenticated with check (
  owner_id = auth.uid() and (public.docs_owned(collection) or public.docs_inbox(collection))
  and (collection <> 'stores' or data->>'status' = 'pending_review')
);
drop policy if exists docs_update on public.docs;
create policy docs_update on public.docs for update to authenticated
  using (owner_id = auth.uid() and public.docs_owned(collection))
  with check (owner_id = auth.uid() and public.docs_owned(collection));
drop policy if exists docs_delete on public.docs;
create policy docs_delete on public.docs for delete to authenticated
  using (owner_id = auth.uid() and public.docs_owned(collection));

-- F14: every confirmation updates the shared stock for that shop + ingredient.
create or replace function public.on_confirmation() returns trigger language plpgsql security definer set search_path = public as $$
declare k text := (new.data->>'storeId') || '_' || (new.data->>'ingredientId'); inv jsonb; kind text := new.data->>'kind';
begin
  if new.collection <> 'confirmations' then return new; end if;
  select data into inv from docs where collection = 'store_inventory' and id = k;
  inv := coalesce(inv, jsonb_build_object('storeId', new.data->>'storeId', 'ingredientId', new.data->>'ingredientId',
         'ingredientName', new.data->>'ingredientName', 'confirmCount', 0, 'priceHistory', '[]'::jsonb));
  inv := inv || jsonb_build_object('lastConfirmedAt', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'));
  if kind = 'soldOut' then
    inv := inv || jsonb_build_object('inStock', false, 'confirmCount', 1);
  else
    inv := inv || jsonb_build_object('inStock', true,
           'confirmCount', case when (inv->>'inStock')::boolean is true then coalesce((inv->>'confirmCount')::int, 0) + 1 else 1 end);
  end if;
  if new.data ? 'price' and (new.data->>'price') is not null then
    inv := inv || jsonb_build_object('price', (new.data->>'price')::numeric, 'currency', new.data->>'currency',
           'priceHistory', coalesce(inv->'priceHistory', '[]'::jsonb) || jsonb_build_array(jsonb_build_object('price', (new.data->>'price')::numeric,
           'at', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))));
  end if;
  insert into docs (collection, id, owner_id, data) values ('store_inventory', k, null, inv)
    on conflict (collection, id) do update set data = excluded.data;
  return new;
end $$;
drop trigger if exists on_confirmation on public.docs;
create trigger on_confirmation after insert on public.docs for each row when (new.collection = 'confirmations') execute function public.on_confirmation();

-- F15: every finished cook updates that recipe's crowd stats ("Cooks say:" shows from 10 cooks).
create or replace function public.on_cook_session() returns trigger language plpgsql security definer set search_path = public as $$
declare rid text := new.data->>'recipeId'; s jsonb; fb jsonb := new.data->'feedback'; n int; ev jsonb; conf jsonb; ext jsonb;
begin
  if rid is null then return new; end if;
  select data into s from docs where collection = 'recipe_truth_scores' and id = rid;
  s := coalesce(s, jsonb_build_object('cooks', 0, 'spiceSum', 0, 'saltSum', 0, 'thick', 0, 'thin', 0, 'swaps', 0, 'confusingSteps', '{}'::jsonb, 'timerExtensions', '{}'::jsonb));
  n := coalesce((s->>'cooks')::int, 0) + 1;
  s := s || jsonb_build_object('cooks', n);
  if fb is not null then
    s := s || jsonb_build_object(
      'spiceSum', coalesce((s->>'spiceSum')::numeric, 0) + coalesce((fb->>'spiceFeel')::numeric, 0),
      'saltSum', coalesce((s->>'saltSum')::numeric, 0) + coalesce((fb->>'saltFeel')::numeric, 0),
      'thick', coalesce((s->>'thick')::int, 0) + case when (fb->>'thickFeel')::int > 0 then 1 else 0 end,
      'thin', coalesce((s->>'thin')::int, 0) + case when (fb->>'thickFeel')::int < 0 then 1 else 0 end,
      'swaps', coalesce((s->>'swaps')::int, 0) + case when jsonb_array_length(coalesce(fb->'swaps', '[]'::jsonb)) > 0 then 1 else 0 end);
  end if;
  conf := coalesce(s->'confusingSteps', '{}'::jsonb); ext := coalesce(s->'timerExtensions', '{}'::jsonb);
  for ev in select * from jsonb_array_elements(coalesce(new.data->'events', '[]'::jsonb)) loop
    if ev->>'type' in ('replay', 'help', 'back') then
      conf := conf || jsonb_build_object(ev->>'step', coalesce((conf->>(ev->>'step'))::int, 0) + 1);
    elsif ev->>'type' = 'timer_extend' then
      ext := ext || jsonb_build_object(ev->>'step', coalesce((ext->>(ev->>'step'))::int, 0) + 1);
    end if;
  end loop;
  s := s || jsonb_build_object('confusingSteps', conf, 'timerExtensions', ext);
  insert into docs (collection, id, owner_id, data) values ('recipe_truth_scores', rid, null, s)
    on conflict (collection, id) do update set data = excluded.data;
  return new;
end $$;
drop trigger if exists on_cook_session on public.docs;
create trigger on_cook_session after insert or update on public.docs for each row when (new.collection = 'cook_sessions') execute function public.on_cook_session();

-- Grandma Mode voice notes / videos: private per user, folder = user id.
insert into storage.buckets (id, name, public) values ('voice', 'voice', false) on conflict (id) do nothing;
drop policy if exists voice_own_read on storage.objects;
create policy voice_own_read on storage.objects for select to authenticated using (bucket_id = 'voice' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists voice_own_write on storage.objects;
create policy voice_own_write on storage.objects for insert to authenticated with check (bucket_id = 'voice' and (storage.foldername(name))[1] = auth.uid()::text);

-- Table privileges (Row Level Security above still decides which rows).
grant usage on schema public to anon, authenticated;
grant select on public.docs to anon, authenticated;
grant insert, update, delete on public.docs to authenticated;
