-- Snow Rush online backend: accounts, scores and the leaderboard.
-- Paste this whole file into the Supabase SQL Editor and press Run. Running it again is safe: players and scores are kept.
--
-- The tables live in a private schema that the public key cannot touch. The game can only call the sr_ functions at the end.

create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
create schema if not exists snow;
revoke all on schema snow from public;

create table if not exists snow.players (
  id       uuid primary key default gen_random_uuid(),
  name     text not null,
  nkey     text not null unique,          -- the name as compared: capitals and look-alike forms folded together
  pass     text not null,                 -- bcrypt, never the password itself
  state    text not null,
  district text not null,
  dkey     text not null,
  created  timestamptz not null default now()
);
create index if not exists players_place on snow.players (state, dkey);

create table if not exists snow.bests (
  player uuid not null references snow.players (id) on delete cascade,
  map    text not null,
  score  bigint not null check (score > 0),
  at     timestamptz not null default now(),
  primary key (player, map)
);
create index if not exists bests_rank on snow.bests (map, score desc);

create table if not exists snow.sessions (
  token  text primary key,                -- sha-256 of the token the browser holds
  player uuid not null references snow.players (id) on delete cascade,
  seen   timestamptz not null default now()
);
create index if not exists sessions_player on snow.sessions (player);

create table if not exists snow.tries (what text not null, at timestamptz not null default now());
create index if not exists tries_what on snow.tries (what, at);

alter table snow.players  enable row level security;
alter table snow.bests    enable row level security;
alter table snow.sessions enable row level security;
alter table snow.tries    enable row level security;

-- A district and state are fixed for good once chosen, whatever code asks.
create or replace function snow.keep_place() returns trigger language plpgsql set search_path = '' as $$
begin
  if (new.state, new.district, new.dkey) is distinct from (old.state, old.district, old.dkey) then
    raise exception 'district and state cannot be changed';
  end if;
  return new;
end $$;
drop trigger if exists keep_place on snow.players;
create trigger keep_place before update on snow.players for each row execute function snow.keep_place();

-- ---------------------------------------------------------------- helpers (not reachable from the game)

create or replace function snow.maps() returns text[] language sql immutable set search_path = '' as
$$ select array['sunset', 'glacier', 'bluebird', 'storm', 'aurora'] $$;

create or replace function snow.states() returns text[] language sql immutable set search_path = '' as $$ select array[
  'Andaman and Nicobar Islands', 'Andhra Pradesh', 'Arunachal Pradesh', 'Assam', 'Bihar', 'Chandigarh', 'Chhattisgarh',
  'Dadra and Nagar Haveli and Daman and Diu', 'Delhi', 'Goa', 'Gujarat', 'Haryana', 'Himachal Pradesh', 'Jammu and Kashmir', 'Jharkhand',
  'Karnataka', 'Kerala', 'Ladakh', 'Lakshadweep', 'Madhya Pradesh', 'Maharashtra', 'Manipur', 'Meghalaya', 'Mizoram', 'Nagaland', 'Odisha',
  'Puducherry', 'Punjab', 'Rajasthan', 'Sikkim', 'Tamil Nadu', 'Telangana', 'Tripura', 'Uttar Pradesh', 'Uttarakhand', 'West Bengal'] $$;

-- Letters, numbers and symbols are all fine. Characters nobody can see are dropped, so two names can never look the same.
create or replace function snow.clean(t text) returns text language sql immutable set search_path = '' as $$
  select btrim(regexp_replace(regexp_replace(normalize(coalesce(t, ''), NFKC),
    '[\u0001-\u0008\u000e-\u001f\u007f-\u009f\u00ad\u034f\u061c\u115f\u1160\u17b4\u17b5\u180b-\u180f\u200b-\u200f\u202a-\u202e\u2060-\u206f\u3164\ue000-\uf8ff\ufeff\uffa0\ufff0-\uffff\U000e0000-\U0010ffff]', '', 'g'),
    '\s+', ' ', 'g')) $$;

create or replace function snow.name_key(t text) returns text language sql immutable set search_path = '' as $$
  select regexp_replace(lower(snow.clean(t) collate "und-x-icu"), '[\ufe00-\ufe0f]', '', 'g') $$;

create or replace function snow.hash(t text) returns text language sql immutable set search_path = '' as
$$ select encode(extensions.digest(t, 'sha256'), 'hex') $$;

-- Where a call came from, as a hash. Only used to slow down guessing, and forgotten after a day.
create or replace function snow.caller() returns text language plpgsql stable set search_path = '' as $$
declare h json;
begin
  h := nullif(current_setting('request.headers', true), '')::json;
  return snow.hash('ip:' || coalesce(h ->> 'cf-connecting-ip', btrim(split_part(h ->> 'x-forwarded-for', ',', 1)), 'none'));
exception when others then return 'none';
end $$;

-- Counts one try and says whether there have been too many.
create or replace function snow.too_many(what text, most int, span interval) returns boolean language plpgsql set search_path = '' as $$
declare n int;
begin
  if random() < 0.02 then delete from snow.tries t where t.at < now() - interval '1 day'; end if;
  insert into snow.tries (what) values (too_many.what);
  select count(*) into n from snow.tries t where t.what = too_many.what and t.at > now() - span;
  return n > most;
end $$;

create or replace function snow.who(p_token text) returns uuid language plpgsql set search_path = '' as $$
declare v uuid;
begin
  if p_token is null or length(p_token) <> 64 then return null; end if;
  select player into v from snow.sessions where token = snow.hash(p_token) and seen > now() - interval '180 days';
  if v is not null then update snow.sessions set seen = now() where token = snow.hash(p_token) and seen < now() - interval '1 day'; end if;
  return v;
end $$;

create or replace function snow.open_session(p uuid) returns text language plpgsql set search_path = '' as $$
declare t text := encode(extensions.gen_random_bytes(32), 'hex');
begin
  insert into snow.sessions (token, player) values (snow.hash(t), p);
  delete from snow.sessions s where s.player = p and s.token not in (select token from snow.sessions where player = p order by seen desc, token limit 10);
  return t;
end $$;

create or replace function snow.me(p uuid) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('name', name, 'state', state, 'district', district,
    'bests', coalesce((select jsonb_object_agg(map, score) from snow.bests where player = p), '{}'::jsonb))
  from snow.players where id = p $$;

-- Rank = players with a higher score + 1, in the district, the state and all of India.
create or replace function snow.ranks(p uuid, m text) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'd', 1 + count(*) filter (where o.state = me.state and o.dkey = me.dkey),
    's', 1 + count(*) filter (where o.state = me.state),
    'i', 1 + count(o.id))
  from snow.players me
  join snow.bests mine on mine.player = me.id and mine.map = m
  left join snow.bests b on b.map = m and b.score > mine.score
  left join snow.players o on o.id = b.player
  where me.id = p group by me.id $$;

-- ---------------------------------------------------------------- what the game can call
-- Expected problems come back as {"error": "..."}, so that counted tries are kept.

create or replace function public.sr_register(p_name text, p_pass text, p_state text, p_district text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_name text := snow.clean(p_name); v_dist text := left(snow.clean(p_district), 40); v uuid;
begin
  if char_length(v_name) not between 3 and 20 or snow.name_key(v_name) = '' then return '{"error":"bad_name"}'; end if;
  if p_pass is null or char_length(p_pass) < 8 or octet_length(p_pass) > 72 then return '{"error":"bad_pass"}'; end if;
  if p_state is null or not p_state = any (snow.states()) then return '{"error":"bad_state"}'; end if;
  if char_length(v_dist) < 2 then return '{"error":"bad_district"}'; end if;
  if snow.too_many('reg:' || snow.caller(), 40, interval '1 hour') then return '{"error":"slow_down"}'; end if;
  if exists (select 1 from snow.players where nkey = snow.name_key(v_name)) then return '{"error":"taken"}'; end if;
  insert into snow.players (name, nkey, pass, state, district, dkey)
    values (v_name, snow.name_key(v_name), extensions.crypt(p_pass, extensions.gen_salt('bf', 10)), p_state, v_dist, lower(v_dist collate "und-x-icu"))
    on conflict (nkey) do nothing returning id into v;
  if v is null then return '{"error":"taken"}'; end if;   -- somebody took it in the same instant
  return jsonb_build_object('token', snow.open_session(v), 'me', snow.me(v));
end $$;

create or replace function public.sr_login(p_name text, p_pass text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare k text := snow.name_key(p_name); r snow.players;
begin
  if snow.too_many('log:' || snow.hash(k) || snow.caller(), 10, interval '15 minutes')
    or snow.too_many('log:' || snow.hash(k), 60, interval '15 minutes')
    or snow.too_many('log:' || snow.caller(), 200, interval '15 minutes') then return '{"error":"slow_down"}'; end if;
  select * into r from snow.players where nkey = k;
  if r.id is null or p_pass is null or octet_length(p_pass) > 72 or extensions.crypt(p_pass, r.pass) <> r.pass then return '{"error":"wrong"}'; end if;
  delete from snow.tries where what = 'log:' || snow.hash(k) || snow.caller();
  return jsonb_build_object('token', snow.open_session(r.id), 'me', snow.me(r.id));
end $$;

create or replace function public.sr_logout(p_token text) returns jsonb
language sql security definer set search_path = '' as $$
  delete from snow.sessions where token = snow.hash(coalesce(p_token, '')); select '{"ok":true}'::jsonb $$;

create or replace function public.sr_me(p_token text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := snow.who(p_token);
begin
  if v is null then return '{"error":"signed_out"}'; end if;
  return jsonb_build_object('me', snow.me(v));
end $$;

-- Only a better score is ever written.
create or replace function public.sr_save(p_token text, p_map text, p_score bigint) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := snow.who(p_token);
begin
  if v is null then return '{"error":"signed_out"}'; end if;
  if p_map is null or not p_map = any (snow.maps()) or p_score is null or p_score not between 1 and 100000000 then return '{"error":"bad_score"}'; end if;
  if snow.too_many('save:' || v, 60, interval '10 minutes') then return '{"error":"slow_down"}'; end if;
  insert into snow.bests as b (player, map, score) values (v, p_map, p_score)
    on conflict (player, map) do update set score = excluded.score, at = now() where excluded.score > b.score;
  return jsonb_build_object('ranks', snow.ranks(v, p_map), 'best', (select score from snow.bests where player = v and map = p_map));
end $$;

create or replace function public.sr_ranks(p_token text, p_map text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := snow.who(p_token);
begin
  if v is null then return '{"error":"signed_out"}'; end if;
  return jsonb_build_object('ranks', snow.ranks(v, p_map));
end $$;

-- The top 50 for a map in 'district', 'state' or 'india'. Anyone can read the India board; the other two need an account.
create or replace function public.sr_board(p_map text, p_scope text, p_token text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v uuid := snow.who(p_token); me snow.players;
begin
  if p_scope is null or p_scope not in ('district', 'state', 'india') then return '{"error":"bad_scope"}'; end if;
  if v is null and p_scope <> 'india' then return '{"error":"signed_out"}'; end if;
  select * into me from snow.players where id = v;
  return jsonb_build_object('rows', coalesce((
    select jsonb_agg(jsonb_build_object('name', x.name, 'state', x.state, 'district', x.district, 'score', x.score, 'me', x.id is not distinct from v) order by x.score desc, x.at)
    from (select p.id, p.name, p.state, p.district, b.score, b.at from snow.bests b join snow.players p on p.id = b.player
      where b.map = p_map and (p_scope = 'india' or p.state = me.state) and (p_scope <> 'district' or p.dkey = me.dkey)
      order by b.score desc, b.at limit 50) x), '[]'::jsonb));
end $$;

-- Districts players in a state already use, so that everyone from one place ranks together.
create or replace function public.sr_districts(p_state text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(d), '[]'::jsonb) from (select min(district) d from snow.players where state = p_state group by dkey order by 1 limit 200) x $$;

-- ---------------------------------------------------------------- who may call what
revoke all on all tables in schema snow from public;
revoke execute on all functions in schema snow from public;
do $$
declare f text; r text;
begin
  foreach f in array array['sr_register(text,text,text,text)', 'sr_login(text,text)', 'sr_logout(text)', 'sr_me(text)', 'sr_save(text,text,bigint)', 'sr_ranks(text,text)', 'sr_board(text,text,text)', 'sr_districts(text)'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    foreach r in array array['anon', 'authenticated'] loop
      execute format('grant execute on function public.%s to %I', f, r);
    end loop;
  end loop;
end $$;
notify pgrst, 'reload schema';

-- ---------------------------------------------------------------- a player forgot their password?
-- There is no email on an account, so you set a new one for them here (change both values, select the line, Run):
--   update snow.players set pass = extensions.crypt('their-new-password', extensions.gen_salt('bf', 10)) where nkey = snow.name_key('TheirName');
