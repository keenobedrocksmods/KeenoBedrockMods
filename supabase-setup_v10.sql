-- Keeno Bedrock Mods: one-time Supabase setup (v4)
-- v4 adds: custom categories you can add yourself. v3 added: mod categories. v2 added: homepage notice + mod of the week, roadmap progress, ratings, comment replies.
-- Run in Supabase: SQL Editor > New query > paste ALL of this > Run.
-- Safe to run again. Owner email: maximk5406@gmail.com
-- Result: everybody can browse AND download free mods with NO login.
-- Accounts are only for comments, likes, votes and bug reports.

-- ============ TABLES ============
create table if not exists public.mods (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  name text not null, version text, description text,
  status text not null default 'free',            -- 'free' or 'early' (in development)
  file_path text, bp_path text, rp_path text,
  images text[] default '{}', video_url text, members_url text,
  mc_version text, requirements text, tags text[] default '{}',
  credits text, featured boolean not null default false,
  category text, changelog jsonb default '[]'::jsonb, sizes jsonb default '{}'::jsonb
);
alter table public.mods add column if not exists progress int;
alter table public.mods add column if not exists updated_at timestamptz;
alter table public.mods add column if not exists category text;
alter table public.mods add column if not exists file_url text;
alter table public.mods add column if not exists kind text not null default 'mod';
alter table public.mods add column if not exists video_path text;
alter table public.mods add column if not exists categories text[] default '{}';
update public.mods set categories = array[category] where category is not null and (categories is null or categories = '{}');
alter table public.mods add column if not exists changelog jsonb default '[]'::jsonb;
alter table public.mods add column if not exists sizes jsonb default '{}'::jsonb;
alter table public.mods add column if not exists images text[] default '{}';
alter table public.mods add column if not exists tags text[] default '{}';
alter table public.mods add column if not exists featured boolean not null default false;
alter table public.mods add column if not exists bp_path text;
alter table public.mods add column if not exists rp_path text;
alter table public.mods add column if not exists mc_version text;
alter table public.mods add column if not exists requirements text;
alter table public.mods add column if not exists credits text;
alter table public.mods add column if not exists video_url text;
alter table public.mods add column if not exists members_url text;

-- remember when a mod was last updated (new version, files or changelog)
create or replace function public.mods_touch() returns trigger language plpgsql as $fn$
begin
  if new.version is distinct from old.version or new.file_path is distinct from old.file_path
     or new.bp_path is distinct from old.bp_path or new.rp_path is distinct from old.rp_path
     or new.changelog is distinct from old.changelog then
    new.updated_at := now();
  end if;
  return new;
end $fn$;
drop trigger if exists mods_touch_updated on public.mods;
create trigger mods_touch_updated before update on public.mods for each row execute function public.mods_touch();

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text, marketing_opt_in boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.downloads (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  mod_id uuid, mod_name text, mod_version text, path text,
  user_id uuid default auth.uid(),
  user_email text default (auth.jwt() ->> 'email')
);

create table if not exists public.feedback (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  type text, mod_id uuid, mod_name text, title text, message text,
  status text not null default 'new', is_public boolean not null default false,
  user_id uuid default auth.uid(), user_email text default (auth.jwt() ->> 'email')
);

create table if not exists public.comments (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  mod_id uuid not null, author text, body text not null,
  approved boolean not null default true, hidden boolean not null default false,
  is_admin boolean not null default false,
  user_id uuid default auth.uid()
);

create table if not exists public.subscribers (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(), email text unique not null
);
create table if not exists public.site_settings (key text primary key, value jsonb);
create table if not exists public.banned_words (word text primary key);
create table if not exists public.banned_users (
  user_id uuid primary key, email text, reason text, created_at timestamptz not null default now()
);
create table if not exists public.reports (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  comment_id bigint, reason text, user_id uuid default auth.uid()
);
create table if not exists public.mod_likes (
  mod_id uuid not null, user_id uuid not null default auth.uid(),
  created_at timestamptz not null default now(), primary key (mod_id, user_id)
);
create table if not exists public.suggestion_votes (
  feedback_id bigint not null, user_id uuid not null default auth.uid(),
  created_at timestamptz not null default now(), primary key (feedback_id, user_id)
);
-- older versions may have left these two tables with different columns; rebuild them if so (they only hold counters)
do $fn$
begin
  if exists (select 1 from information_schema.tables where table_schema = 'public' and table_name = 'site_counters')
     and (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'site_counters' and column_name in ('key', 'value')) < 2 then
    drop table public.site_counters;
  end if;
  if exists (select 1 from information_schema.tables where table_schema = 'public' and table_name = 'daily_visits')
     and (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'daily_visits' and column_name in ('day', 'n')) < 2 then
    drop table public.daily_visits;
  end if;
end $fn$;
create table if not exists public.site_counters (key text primary key, value bigint not null default 0);
create table if not exists public.daily_visits (day date primary key, n bigint not null default 0);

-- v2 additions: ratings table and comment replies (column types follow your existing id columns)
do $fn$
declare mt text; ct text;
begin
  select format_type(atttypid, atttypmod) into mt from pg_attribute where attrelid = 'public.mods'::regclass and attname = 'id';
  select format_type(atttypid, atttypmod) into ct from pg_attribute where attrelid = 'public.comments'::regclass and attname = 'id';
  execute format('create table if not exists public.mod_ratings (mod_id %s not null, user_id uuid not null default auth.uid(), stars int not null check (stars between 1 and 5), created_at timestamptz not null default now(), primary key (mod_id, user_id))', mt);
  execute format('alter table public.comments add column if not exists parent_id %s', ct);
end $fn$;

-- ============ HELPER FUNCTIONS ============
create or replace function public.is_owner() returns boolean language sql stable as $fn$
  select coalesce(auth.jwt() ->> 'email', '') = 'maximk5406@gmail.com'
$fn$;

create or replace function public.is_banned() returns boolean language sql stable security definer set search_path = public as $fn$
  select exists (select 1 from public.banned_users where user_id = auth.uid())
$fn$;

create or replace function public.has_blocked_word(t text) returns boolean language sql stable security definer set search_path = public as $fn$
  select exists (select 1 from public.banned_words w where position(lower(w.word) in lower(coalesce(t,''))) > 0)
$fn$;

-- new account -> profile row
create or replace function public.handle_new_user() returns trigger language plpgsql security definer set search_path = public as $fn$
begin
  insert into public.profiles (id, email, marketing_opt_in)
  values (new.id, new.email, coalesce((new.raw_user_meta_data ->> 'marketing_opt_in')::boolean, false))
  on conflict (id) do nothing;
  return new;
end $fn$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users for each row execute function public.handle_new_user();

-- comments: owner flag, word filter, optional approval
create or replace function public.comment_before_insert() returns trigger language plpgsql security definer set search_path = public as $fn$
declare moderate boolean := false;
begin
  new.is_admin := public.is_owner();
  begin
    select coalesce((value)::text = 'true', false) into moderate from public.site_settings where key = 'moderate_comments';
  exception when others then moderate := false; end;
  if not new.is_admin then
    if public.has_blocked_word(new.body) then new.approved := false; new.hidden := true;
    elsif moderate then new.approved := false; end if;
  else new.approved := true; new.hidden := false; end if;
  return new;
end $fn$;
drop trigger if exists comments_before_insert on public.comments;
create trigger comments_before_insert before insert on public.comments for each row execute function public.comment_before_insert();

-- 3 reports hides a comment
create or replace function public.report_after_insert() returns trigger language plpgsql security definer set search_path = public as $fn$
begin
  if (select count(*) from public.reports where comment_id = new.comment_id) >= 3 then
    update public.comments set hidden = true where id = new.comment_id;
  end if;
  return new;
end $fn$;
drop trigger if exists reports_after_insert on public.reports;
create trigger reports_after_insert after insert on public.reports for each row execute function public.report_after_insert();

-- ============ PUBLIC STATS (anyone) ============
-- remove older versions first (their return type may differ)
drop function if exists public.download_stats();
do $fn$
declare r record;
begin
  for r in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname in ('visit_stats', 'register_visit', 'download_stats') loop
    execute 'drop function if exists ' || r.sig || ' cascade';
  end loop;
end $fn$;
drop function if exists public.visit_stats();
drop function if exists public.register_visit();
drop view if exists public.public_suggestions;

create or replace function public.download_stats() returns jsonb language sql stable security definer set search_path = public as $fn$
  select jsonb_build_object(
    'total', (select count(*) from public.downloads),
    'per_mod', coalesce((select jsonb_object_agg(mod_id::text, n) from (select mod_id, count(*) n from public.downloads where mod_id is not null group by mod_id) a), '{}'::jsonb),
    'likes', coalesce((select jsonb_object_agg(mod_id::text, n) from (select mod_id, count(*) n from public.mod_likes group by mod_id) b), '{}'::jsonb),
    'ratings', coalesce((select jsonb_object_agg(mod_id::text, jsonb_build_object('avg', round(a, 2), 'n', n)) from (select mod_id, avg(stars) a, count(*) n from public.mod_ratings group by mod_id) c), '{}'::jsonb)
  )
$fn$;
grant execute on function public.download_stats() to anon, authenticated;

-- visits: counted by anyone, READ by the owner only
create or replace function public.register_visit() returns void language plpgsql security definer set search_path = public as $fn$
begin
  insert into public.daily_visits (day, n) values (current_date, 1)
  on conflict (day) do update set n = public.daily_visits.n + 1;
  insert into public.site_counters (key, value) values ('visits', 1)
  on conflict (key) do update set value = public.site_counters.value + 1;
end $fn$;
grant execute on function public.register_visit() to anon, authenticated;

create or replace function public.visit_stats() returns jsonb language plpgsql stable security definer set search_path = public as $fn$
begin
  if not public.is_owner() then return null; end if;
  return jsonb_build_object(
    'total', coalesce((select value from public.site_counters where key = 'visits'), 0),
    'today', coalesce((select n from public.daily_visits where day = current_date), 0),
    'week', coalesce((select sum(n) from public.daily_visits where day > current_date - 7), 0)
  );
end $fn$;
grant execute on function public.visit_stats() to authenticated;
revoke execute on function public.visit_stats() from anon;

-- public list of suggestions the owner approved (Requests tab)
create or replace view public.public_suggestions with (security_invoker = false) as
  select f.id, f.created_at, f.title, f.message, f.status, f.mod_name,
         (select count(*) from public.suggestion_votes v where v.feedback_id = f.id) as votes
  from public.feedback f where f.is_public = true;
grant select on public.public_suggestions to anon, authenticated;

-- ============ ROW LEVEL SECURITY ============
do $fn$
declare t text;
begin
  foreach t in array array['mods','profiles','downloads','feedback','comments','subscribers','site_settings',
    'banned_words','banned_users','reports','mod_likes','suggestion_votes','mod_ratings','site_counters','daily_visits']
  loop execute format('alter table public.%I enable row level security', t); end loop;
end $fn$;

do $fn$
declare r record;
begin
  for r in select schemaname, tablename, policyname from pg_policies
    where schemaname = 'public' and policyname like 'keeno\_%' escape '\'
  loop execute format('drop policy %I on %I.%I', r.policyname, r.schemaname, r.tablename); end loop;
end $fn$;

-- mods: EVERYONE reads (no login). Only the owner writes.
create policy keeno_mods_read   on public.mods for select to anon, authenticated using (true);
create policy keeno_mods_write  on public.mods for all to authenticated using (public.is_owner()) with check (public.is_owner());

-- downloads: anyone (even logged out) logs one; owner reads
create policy keeno_dl_insert on public.downloads for insert to anon, authenticated with check (true);
create policy keeno_dl_read   on public.downloads for select to authenticated using (public.is_owner());

-- profiles
create policy keeno_prof_own   on public.profiles for select to authenticated using (id = auth.uid() or public.is_owner());
create policy keeno_prof_upd   on public.profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

-- feedback (bug reports / requests): members send; owner manages
create policy keeno_fb_insert on public.feedback for insert to authenticated with check (not public.is_banned());
create policy keeno_fb_read   on public.feedback for select to authenticated using (public.is_owner() or user_id = auth.uid());
create policy keeno_fb_owner  on public.feedback for update to authenticated using (public.is_owner()) with check (public.is_owner());

-- comments
create policy keeno_cm_read   on public.comments for select to anon, authenticated using ((approved and not hidden) or public.is_owner() or user_id = auth.uid());
create policy keeno_cm_insert on public.comments for insert to authenticated with check (not public.is_banned());
create policy keeno_cm_owner  on public.comments for update to authenticated using (public.is_owner()) with check (public.is_owner());
create policy keeno_cm_del    on public.comments for delete to authenticated using (public.is_owner() or user_id = auth.uid());

-- email list
create policy keeno_sub_insert on public.subscribers for insert to anon, authenticated with check (true);
create policy keeno_sub_read   on public.subscribers for select to authenticated using (public.is_owner());

-- settings / moderation
create policy keeno_set_read  on public.site_settings for select to authenticated using (public.is_owner());
create policy keeno_set_public on public.site_settings for select to anon, authenticated using (key in ('notice', 'motw', 'categories'));
create policy keeno_set_write on public.site_settings for all to authenticated using (public.is_owner()) with check (public.is_owner());
create policy keeno_bw_all    on public.banned_words for all to authenticated using (public.is_owner()) with check (public.is_owner());
create policy keeno_bu_all    on public.banned_users for all to authenticated using (public.is_owner()) with check (public.is_owner());
create policy keeno_rp_insert on public.reports for insert to authenticated with check (not public.is_banned());
create policy keeno_rp_read   on public.reports for select to authenticated using (public.is_owner());

-- likes / votes
create policy keeno_lk_read   on public.mod_likes for select to anon, authenticated using (true);
create policy keeno_lk_ins    on public.mod_likes for insert to authenticated with check (user_id = auth.uid() and not public.is_banned());
create policy keeno_lk_del    on public.mod_likes for delete to authenticated using (user_id = auth.uid());
create policy keeno_rt_read on public.mod_ratings for select to authenticated using (user_id = auth.uid() or public.is_owner());
create policy keeno_rt_ins  on public.mod_ratings for insert to authenticated with check (user_id = auth.uid() and not public.is_banned());
create policy keeno_rt_upd  on public.mod_ratings for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy keeno_sv_read   on public.suggestion_votes for select to authenticated using (user_id = auth.uid() or public.is_owner());
create policy keeno_sv_ins    on public.suggestion_votes for insert to authenticated with check (user_id = auth.uid() and not public.is_banned());
create policy keeno_sv_del    on public.suggestion_votes for delete to authenticated using (user_id = auth.uid());

-- counters: only through the functions above (no direct policies)

-- ============ GRANTS ============
grant usage on schema public to anon, authenticated;
grant select on public.mods, public.mod_likes to anon;
grant insert on public.downloads, public.subscribers to anon;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant usage, select on all sequences in schema public to anon, authenticated;

-- ============ FILE STORAGE (private bucket "mods") ============
insert into storage.buckets (id, name, public) values ('mods', 'mods', false) on conflict (id) do nothing;

drop policy if exists "keeno public download" on storage.objects;
drop policy if exists "keeno owner files" on storage.objects;

-- Anyone, logged in or not, can download files of FREE mods (and the pictures).
-- Files of "In development" (early) mods stay locked for visitors.
create policy "keeno public download" on storage.objects for select to anon, authenticated using (
  bucket_id = 'mods' and not exists (
    select 1 from public.mods m
    where m.status = 'early' and (m.file_path = name or m.bp_path = name or m.rp_path = name)
  )
);
-- The owner can upload, replace, delete and download everything.
create policy "keeno owner files" on storage.objects for all to authenticated
  using (bucket_id = 'mods' and public.is_owner()) with check (bucket_id = 'mods' and public.is_owner());

notify pgrst, 'reload schema';
