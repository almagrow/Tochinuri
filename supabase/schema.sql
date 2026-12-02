-- TochiNuri · estructura COMPLETA de la base de datos (proyecto "tochinuri" de Supabase, ref oystbpatrbppgbpeqjqp)
--
-- Volcado del 02/12/2026 desde la base de datos real, para poder recrearla desde cero.
-- Orden: extensiones → esquema privado → tablas → índices → políticas (RLS) → funciones → permisos → tarea programada.
--
-- Qué NO está aquí (a propósito):
--   · Los VALORES de app_private.settings (claves VAPID y secreto del cron). Son secretos: hay que ponerlos a mano (ver más abajo).
--   · El esquema "hub" (notas, config, uso_mcp): no es de TochiNuri, comparte el mismo proyecto.
--   · La función Edge "push-reminders" (su código vive en Supabase, no en este repositorio).
--   · Ajustes de Auth (Site URL, Redirect URLs, SMTP, protección de contraseñas filtradas): se configuran en el panel de Supabase.
--
-- Migraciones posteriores que ya están incluidas en este archivo: v81 (solicitudes de amistad), v89 (días de aviso),
-- v92 (push_due lee el reto como goal), v99 (retos por ejercicio y ánimos), v134 (estadísticas de administración).
-- Los archivos v99_*.sql y v134_*.sql se conservan solo como histórico.

-- ───────────────────────── Extensiones ─────────────────────────
create extension if not exists pgcrypto with schema extensions;
create extension if not exists "uuid-ossp" with schema extensions;
create extension if not exists pg_cron;
create extension if not exists pg_net;

-- ───────────────────────── Esquema privado ─────────────────────────
-- Guarda secretos. No está expuesto por la API.
create schema if not exists app_private;
create table if not exists app_private.settings (
  k text not null primary key,
  v text not null
);
-- Claves que debe tener (rellenar a mano, NO guardar sus valores en el repositorio):
--   vapid_pub    clave pública VAPID (la lee push_pub_key())
--   vapid_priv   clave privada VAPID (la usa la función Edge push-reminders)
--   cron_secret  secreto que el cron envía en la cabecera x-cron-secret a la función Edge
-- Ejemplo:  insert into app_private.settings(k,v) values ('cron_secret','<valor>') on conflict (k) do update set v=excluded.v;
alter table app_private.settings enable row level security;

-- ───────────────────────── Tablas ─────────────────────────
create table if not exists public.admins (
  user_id uuid not null,
  constraint admins_pkey primary key (user_id),
  constraint admins_user_id_fkey foreign key (user_id) references auth.users(id) on delete cascade
);
alter table public.admins enable row level security;

create table if not exists public.docs (
  user_id uuid not null default auth.uid(),
  id text not null,
  data jsonb not null,
  updated_at timestamp with time zone not null default now(),
  constraint docs_pkey primary key (user_id, id),
  constraint docs_user_id_fkey foreign key (user_id) references auth.users(id) on delete cascade
);
alter table public.docs enable row level security;

create table if not exists public.shop (
  id text not null,
  data jsonb not null,
  created_at timestamp with time zone not null default now(),
  constraint shop_pkey primary key (id)
);
alter table public.shop enable row level security;

create table if not exists public.events (
  id bigint generated always as identity not null,
  user_id uuid not null default auth.uid(),
  session_id text not null,
  type text not null,
  view text,
  seconds integer,
  created_at timestamp with time zone not null default now(),
  constraint events_pkey primary key (id),
  constraint events_user_id_fkey foreign key (user_id) references auth.users(id) on delete cascade
);
alter table public.events enable row level security;

create table if not exists public.free_shop (
  user_id uuid not null,
  granted_at timestamp with time zone not null default now(),
  constraint free_shop_pkey primary key (user_id),
  constraint free_shop_user_id_fkey foreign key (user_id) references auth.users(id) on delete cascade
);
alter table public.free_shop enable row level security;

-- Amigos
create table if not exists public.friend_profiles (
  user_id uuid not null,
  code text not null,
  name text not null default ''::text,
  stats jsonb not null default '{}'::jsonb,
  updated_at timestamp with time zone not null default now(),
  constraint friend_profiles_pkey primary key (user_id),
  constraint friend_profiles_code_key unique (code),
  constraint friend_profiles_user_id_fkey foreign key (user_id) references auth.users(id) on delete cascade
);
alter table public.friend_profiles enable row level security;

create table if not exists public.friendships (
  user_id uuid not null,
  friend_id uuid not null,
  created_at timestamp with time zone not null default now(),
  constraint friendships_pkey primary key (user_id, friend_id),
  constraint friendships_check check ((user_id <> friend_id)),
  constraint friendships_friend_id_fkey foreign key (friend_id) references auth.users(id) on delete cascade,
  constraint friendships_user_id_fkey foreign key (user_id) references auth.users(id) on delete cascade
);
alter table public.friendships enable row level security;

create table if not exists public.friend_requests (
  from_user uuid not null,
  to_user uuid not null,
  created_at timestamp with time zone not null default now(),
  constraint friend_requests_pkey primary key (from_user, to_user),
  constraint friend_requests_from_user_fkey foreign key (from_user) references auth.users(id) on delete cascade,
  constraint friend_requests_to_user_fkey foreign key (to_user) references auth.users(id) on delete cascade
);
alter table public.friend_requests enable row level security;

create table if not exists public.friend_reactions (
  from_user uuid not null,
  to_user uuid not null,
  wid text not null,
  emoji text not null,
  created_at timestamp with time zone not null default now(),
  constraint friend_reactions_pkey primary key (from_user, to_user, wid),
  constraint friend_reactions_emoji_check check ((emoji = any (array['fire'::text, 'muscle'::text, 'clap'::text]))),
  constraint friend_reactions_wid_check check ((length(wid) <= 40)),
  constraint friend_reactions_from_user_fkey foreign key (from_user) references auth.users(id) on delete cascade,
  constraint friend_reactions_to_user_fkey foreign key (to_user) references auth.users(id) on delete cascade
);
alter table public.friend_reactions enable row level security;

create table if not exists public.friend_duels (
  id uuid not null default gen_random_uuid(),
  a uuid not null,
  b uuid not null,
  kind text not null,
  stake integer not null,
  wk date not null,
  status text not null default 'pending'::text,
  a_score integer not null default 0,
  b_score integer not null default 0,
  created_at timestamp with time zone not null default now(),
  ex text,
  mode text not null default 'vs'::text,
  constraint friend_duels_pkey primary key (id),
  constraint friend_duels_check check ((a <> b)),
  constraint friend_duels_ex_chk check (((kind = 'ex'::text) = ((ex is not null) and ((length(ex) >= 1) and (length(ex) <= 60))))),
  constraint friend_duels_kind_chk check ((kind = any (array['days'::text, 'kg'::text, 'ex'::text]))),
  constraint friend_duels_mode_chk check ((mode = any (array['vs'::text, 'team'::text]))),
  constraint friend_duels_stake_chk check ((stake = any (array[0, 20, 50, 100]))),
  constraint friend_duels_status_check check ((status = any (array['pending'::text, 'accepted'::text, 'declined'::text, 'cancelled'::text]))),
  constraint friend_duels_a_fkey foreign key (a) references auth.users(id) on delete cascade,
  constraint friend_duels_b_fkey foreign key (b) references auth.users(id) on delete cascade
);
alter table public.friend_duels enable row level security;

create table if not exists public.friend_nudges (
  id uuid not null default gen_random_uuid(),
  from_user uuid not null,
  to_user uuid not null,
  msg text not null,
  created_at timestamp with time zone not null default now(),
  seen_at timestamp with time zone,
  constraint friend_nudges_pkey primary key (id),
  constraint friend_nudges_check check ((from_user <> to_user)),
  constraint friend_nudges_msg_check check (((length(msg) >= 1) and (length(msg) <= 80))),
  constraint friend_nudges_from_user_fkey foreign key (from_user) references auth.users(id) on delete cascade,
  constraint friend_nudges_to_user_fkey foreign key (to_user) references auth.users(id) on delete cascade
);
alter table public.friend_nudges enable row level security;

create table if not exists public.wod_shares (
  id uuid not null default gen_random_uuid(),
  a uuid not null,
  b uuid not null,
  wod jsonb not null,
  lower_better boolean not null default true,
  a_res text,
  a_score numeric,
  b_res text,
  b_score numeric,
  status text not null default 'pending'::text,
  created_at timestamp with time zone not null default now(),
  done_at timestamp with time zone,
  constraint wod_shares_pkey primary key (id),
  constraint wod_shares_status_check check ((status = any (array['pending'::text, 'done'::text, 'declined'::text]))),
  constraint wod_shares_a_fkey foreign key (a) references auth.users(id) on delete cascade,
  constraint wod_shares_b_fkey foreign key (b) references auth.users(id) on delete cascade
);
alter table public.wod_shares enable row level security;

-- Grupos cooperativos
create table if not exists public.coop_groups (
  id uuid not null default gen_random_uuid(),
  name text not null,
  code text not null,
  owner uuid not null,
  created_at timestamp with time zone not null default now(),
  constraint coop_groups_pkey primary key (id),
  constraint coop_groups_code_key unique (code),
  constraint coop_groups_name_check check (((char_length(name) >= 1) and (char_length(name) <= 40)))
);
alter table public.coop_groups enable row level security;

create table if not exists public.coop_members (
  group_id uuid not null,
  user_id uuid not null,
  name text not null default ''::text,
  joined_at timestamp with time zone not null default now(),
  constraint coop_members_pkey primary key (group_id, user_id),
  constraint coop_members_group_id_fkey foreign key (group_id) references public.coop_groups(id) on delete cascade
);
alter table public.coop_members enable row level security;

create table if not exists public.coop_days (
  group_id uuid not null,
  user_id uuid not null,
  day date not null,
  kind text not null,
  n integer not null,
  constraint coop_days_pkey primary key (group_id, user_id, day, kind),
  constraint coop_days_kind_check check ((kind = any (array['cf'::text, 'gym'::text]))),
  constraint coop_days_n_check check (((n >= 1) and (n <= 20))),
  constraint coop_days_group_id_fkey foreign key (group_id) references public.coop_groups(id) on delete cascade
);
alter table public.coop_days enable row level security;

create table if not exists public.coop_events (
  id uuid not null default gen_random_uuid(),
  group_id uuid not null,
  user_id uuid not null,
  kind text not null default 'other'::text,
  text text not null,
  ekey text not null,
  created_at timestamp with time zone not null default now(),
  day date not null default ((now() at time zone 'Europe/Madrid'::text))::date,
  amt numeric,
  constraint coop_events_pkey primary key (id),
  constraint coop_events_group_id_user_id_ekey_key unique (group_id, user_id, ekey),
  constraint coop_events_amt_check check (((amt is null) or ((amt >= (0)::numeric) and (amt < (1000)::numeric)))),
  constraint coop_events_text_check check (((char_length(text) >= 1) and (char_length(text) <= 120))),
  constraint coop_events_group_id_fkey foreign key (group_id) references public.coop_groups(id) on delete cascade
);
alter table public.coop_events enable row level security;

create table if not exists public.coop_challenges (
  id uuid not null default gen_random_uuid(),
  group_id uuid not null,
  title text not null,
  kind text not null,
  target integer not null,
  starts date not null,
  ends date not null,
  created_by uuid not null,
  created_at timestamp with time zone not null default now(),
  constraint coop_challenges_pkey primary key (id),
  constraint coop_challenges_kind_check check ((kind = any (array['total'::text, 'each'::text, 'km'::text, 'variety'::text]))),
  constraint coop_challenges_target_check check (((target >= 1) and (target <= 500))),
  constraint coop_challenges_title_check check (((char_length(title) >= 1) and (char_length(title) <= 60))),
  constraint coop_challenges_group_id_fkey foreign key (group_id) references public.coop_groups(id) on delete cascade
);
alter table public.coop_challenges enable row level security;

-- Avisos (notificaciones push)
create table if not exists public.push_subs (
  endpoint text not null,
  user_id uuid not null,
  p256dh text not null,
  auth text not null,
  created_at timestamp with time zone not null default now(),
  constraint push_subs_pkey primary key (endpoint),
  constraint push_subs_user_id_fkey foreign key (user_id) references auth.users(id) on delete cascade
);
alter table public.push_subs enable row level security;

create table if not exists public.push_prefs (
  user_id uuid not null,
  enabled boolean not null default true,
  idle_days integer not null default 3,
  streak boolean not null default true,
  hour integer not null default 19,
  updated_at timestamp with time zone not null default now(),
  days smallint[] not null default '{}'::smallint[],
  constraint push_prefs_pkey primary key (user_id),
  constraint push_prefs_days_ok check ((days <@ array[(1)::smallint, (2)::smallint, (3)::smallint, (4)::smallint, (5)::smallint, (6)::smallint, (7)::smallint])),
  constraint push_prefs_hour_check check (((hour >= 6) and (hour <= 23))),
  constraint push_prefs_idle_days_check check (((idle_days >= 1) and (idle_days <= 14))),
  constraint push_prefs_user_id_fkey foreign key (user_id) references auth.users(id) on delete cascade
);
alter table public.push_prefs enable row level security;

create table if not exists public.push_log (
  user_id uuid not null,
  day date not null,
  kind text not null,
  constraint push_log_pkey primary key (user_id, day, kind),
  constraint push_log_user_id_fkey foreign key (user_id) references auth.users(id) on delete cascade
);
alter table public.push_log enable row level security;

-- Las tablas coop_*, friend_duels, friend_nudges, friend_reactions, friend_requests, push_log y wod_shares
-- tienen RLS activado y NINGUNA política a propósito: nadie puede leerlas ni escribirlas directamente desde la API;
-- solo se usan a través de las funciones SECURITY DEFINER de más abajo.

-- ───────────────────────── Índices ─────────────────────────
create index if not exists coop_challenges_g on public.coop_challenges using btree (group_id, ends);
create index if not exists coop_events_day on public.coop_events using btree (group_id, day);
create index if not exists coop_events_g on public.coop_events using btree (group_id, created_at desc);
create index if not exists coop_members_u on public.coop_members using btree (user_id);
create index if not exists events_created_at_idx on public.events using btree (created_at desc);
create index if not exists events_user_created_idx on public.events using btree (user_id, created_at desc);
create index if not exists events_user_id_idx on public.events using btree (user_id);
create index if not exists fd_a on public.friend_duels using btree (a, wk);
create index if not exists fd_b on public.friend_duels using btree (b, wk);
create index if not exists friend_nudges_to_idx on public.friend_nudges using btree (to_user, created_at desc);
create index if not exists friend_reactions_to_idx on public.friend_reactions using btree (to_user, created_at desc);
create index if not exists friend_requests_to on public.friend_requests using btree (to_user);
create index if not exists friendships_friend_idx on public.friendships using btree (friend_id);
create index if not exists push_subs_user_idx on public.push_subs using btree (user_id);
create index if not exists wod_shares_a_idx on public.wod_shares using btree (a, created_at desc);
create index if not exists wod_shares_b_idx on public.wod_shares using btree (b, created_at desc);
-- Falta (aviso del asesor de rendimiento de Supabase): índice para la clave ajena friend_nudges.from_user.
create index if not exists friend_nudges_from_idx on public.friend_nudges using btree (from_user);

-- ───────────────────────── Funciones auxiliares (las usan las políticas) ─────────────────────────
CREATE OR REPLACE FUNCTION public.is_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$ select exists (select 1 from public.admins where user_id = (select auth.uid())) $function$;

CREATE OR REPLACE FUNCTION public.madrid_monday()
 RETURNS date
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select ((now() at time zone 'Europe/Madrid')::date - (extract(isodow from (now() at time zone 'Europe/Madrid'))::int-1)) $function$;

-- ───────────────────────── Políticas (RLS) ─────────────────────────
create policy "admins: ver si soy admin" on public.admins as permissive for select to authenticated
  using ((( select auth.uid() as uid) = user_id));
create policy "docs: borrar los míos" on public.docs as permissive for delete to authenticated
  using ((( select auth.uid() as uid) = user_id));
create policy "docs: cambiar los míos" on public.docs as permissive for update to authenticated
  using ((( select auth.uid() as uid) = user_id))
  with check ((( select auth.uid() as uid) = user_id));
create policy "docs: crear los míos" on public.docs as permissive for insert to authenticated
  with check ((( select auth.uid() as uid) = user_id));
create policy "docs: leer los míos" on public.docs as permissive for select to authenticated
  using ((( select auth.uid() as uid) = user_id));
create policy "events: apuntar la mía" on public.events as permissive for insert to authenticated
  with check ((( select auth.uid() as uid) = user_id));
create policy "events: leer la mía o admin" on public.events as permissive for select to authenticated
  using (((( select auth.uid() as uid) = user_id) or ( select is_admin() as is_admin)));
create policy free_shop_own_read on public.free_shop as permissive for select to authenticated
  using ((user_id = ( select auth.uid() as uid)));
create policy "fp own read" on public.friend_profiles as permissive for select to authenticated
  using ((user_id = ( select auth.uid() as uid)));
create policy "fs own read" on public.friendships as permissive for select to authenticated
  using ((user_id = ( select auth.uid() as uid)));
create policy "pp own" on public.push_prefs as permissive for all to authenticated
  using ((user_id = ( select auth.uid() as uid)))
  with check ((user_id = ( select auth.uid() as uid)));
create policy "ps own" on public.push_subs as permissive for all to authenticated
  using ((user_id = ( select auth.uid() as uid)))
  with check ((user_id = ( select auth.uid() as uid)));
create policy "shop: añadir (admin)" on public.shop as permissive for insert to authenticated
  with check (( select is_admin() as is_admin));
create policy "shop: cambiar (admin)" on public.shop as permissive for update to authenticated
  using (( select is_admin() as is_admin))
  with check (( select is_admin() as is_admin));
create policy "shop: quitar (admin)" on public.shop as permissive for delete to authenticated
  using (( select is_admin() as is_admin));
create policy "shop: ver" on public.shop as permissive for select to authenticated
  using (true);

-- ───────────────────────── Funciones: administración ─────────────────────────
CREATE OR REPLACE FUNCTION public.admin_set_free_shop(target uuid, allow boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not exists (select 1 from public.admins a where a.user_id = (select auth.uid())) then
    raise exception 'Solo para administradoras';
  end if;
  if allow then
    insert into public.free_shop(user_id) values (target) on conflict (user_id) do nothing;
  else
    delete from public.free_shop where user_id = target;
  end if;
end $function$;

CREATE OR REPLACE FUNCTION public.admin_usage_stats(p_days integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  tz constant text := 'Europe/Madrid';
  n integer := greatest(1, least(coalesce(p_days, 30), 365));
  today date := (now() at time zone 'Europe/Madrid')::date;
  first_day date;
  since timestamptz;
  today_start timestamptz;
  res jsonb;
begin
  if not exists (select 1 from public.admins a where a.user_id = (select auth.uid())) then
    raise exception 'Solo para administradoras';
  end if;
  first_day := today - (n - 1);
  since := first_day::timestamp at time zone tz;
  today_start := today::timestamp at time zone tz;

  with ev as (
    select e.user_id, e.session_id, e.type, e.view, e.seconds,
           (e.created_at at time zone tz)::date as dia
    from public.events e where e.created_at >= since
  )
  select jsonb_build_object(
    'days', n, 'today', today, 'since', since,
    'totals', jsonb_build_object(
      'users',         (select count(*) from auth.users),
      'new_users',     (select count(*) from auth.users u where u.created_at >= since),
      'active_today',  (select count(distinct e.user_id) from public.events e where e.created_at >= today_start),
      'active_7',      (select count(distinct e.user_id) from public.events e where e.created_at >= now() - interval '7 days'),
      'active_period', (select count(distinct user_id) from ev),
      'sessions',      (select count(distinct session_id) from ev),
      'secs',          (select coalesce(sum(seconds), 0) from ev where type = 'time'),
      'events',        (select count(*) from ev),
      'installed',     (select count(distinct user_id) from ev where type = 'start' and view = 'app instalada'),
      'workouts',      (select count(*) from public.docs d where d.id <> '_profile' and d.updated_at >= since)
    ),
    'daily', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'd', g.dia, 'users', coalesce(x.users, 0), 'sessions', coalesce(x.sessions, 0),
               'events', coalesce(x.events, 0), 'secs', coalesce(x.secs, 0), 'signups', coalesce(s.n, 0))
             order by g.dia), '[]'::jsonb)
      from (select gs::date as dia from generate_series(first_day::timestamp, today::timestamp, interval '1 day') gs) g
      left join (select dia, count(distinct user_id) users, count(distinct session_id) sessions, count(*) events,
                        coalesce(sum(seconds) filter (where type = 'time'), 0) secs
                 from ev group by dia) x on x.dia = g.dia
      left join (select (u.created_at at time zone tz)::date as dia, count(*) n
                 from auth.users u where u.created_at >= since group by 1) s on s.dia = g.dia
    ),
    'views', (
      select coalesce(jsonb_object_agg(v.view, v.n), '{}'::jsonb)
      from (select view, count(*) n from ev where type = 'view' and view is not null and view <> 'usage' group by view) v
    ),
    'view_secs', (
      select coalesce(jsonb_object_agg(v.view, v.n), '{}'::jsonb)
      from (select view, sum(seconds) n from ev where type = 'time' and view is not null and seconds > 0 group by view) v
    ),
    'per_user', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'user_id', p.user_id, 'sessions', p.sessions, 'secs', p.secs, 'days', p.days, 'top_view', p.top_view)), '[]'::jsonb)
      from (
        select e.user_id, count(distinct e.session_id) sessions,
               coalesce(sum(e.seconds) filter (where e.type = 'time'), 0) secs,
               count(distinct e.dia) days,
               (select e2.view from ev e2
                 where e2.user_id = e.user_id and e2.type = 'view' and e2.view is not null and e2.view <> 'usage'
                 group by e2.view order by count(*) desc limit 1) top_view
        from ev e group by e.user_id
      ) p
    )
  ) into res;
  return res;
end $function$;

CREATE OR REPLACE FUNCTION public.admin_user_list()
 RETURNS TABLE(user_id uuid, email text, created_at timestamp with time zone, last_sign_in_at timestamp with time zone, workouts bigint, name text, free_shop boolean, is_admin boolean, last_seen timestamp with time zone, last_data timestamp with time zone, last_workout timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not exists (select 1 from public.admins a where a.user_id = (select auth.uid())) then
    raise exception 'Solo para administradoras';
  end if;
  return query
    select u.id, u.email::text, u.created_at, u.last_sign_in_at,
      (select count(*) from public.docs d where d.user_id = u.id and d.id <> '_profile'),
      (select d.data->>'name' from public.docs d where d.user_id = u.id and d.id = '_profile'),
      exists (select 1 from public.free_shop f where f.user_id = u.id),
      exists (select 1 from public.admins a2 where a2.user_id = u.id),
      (select max(e.created_at) from public.events e where e.user_id = u.id),
      (select max(d.updated_at) from public.docs d where d.user_id = u.id),
      (select max(d.updated_at) from public.docs d where d.user_id = u.id and d.id <> '_profile')
    from auth.users u order by u.created_at;
end $function$;

-- Versión antigua de admin_user_list (la app ya no la usa; se conserva por compatibilidad. Se puede borrar).
CREATE OR REPLACE FUNCTION public.admin_users()
 RETURNS TABLE(user_id uuid, email text, created_at timestamp with time zone, last_sign_in_at timestamp with time zone, workouts bigint, name text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not exists (select 1 from public.admins a where a.user_id = (select auth.uid())) then
    raise exception 'Solo para administradoras';
  end if;
  return query
    select u.id, u.email::text, u.created_at, u.last_sign_in_at,
      (select count(*) from public.docs d where d.user_id = u.id and d.id <> '_profile'),
      (select d.data->>'name' from public.docs d where d.user_id = u.id and d.id = '_profile')
    from auth.users u order by u.created_at;
end $function$;

CREATE OR REPLACE FUNCTION public.has_free_shop()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ select exists (select 1 from public.free_shop where user_id = (select auth.uid())) $function$;

CREATE OR REPLACE FUNCTION public.delete_my_account()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid := (select auth.uid());
begin
  if uid is null then raise exception 'Sin sesión'; end if;
  delete from public.coop_events where user_id = uid;
  delete from public.coop_days where user_id = uid;
  delete from public.coop_members where user_id = uid;
  delete from public.coop_groups g where not exists(select 1 from public.coop_members m where m.group_id=g.id);
  delete from auth.users where id = uid;
end $function$;

-- ───────────────────────── Funciones: amigos ─────────────────────────
CREATE OR REPLACE FUNCTION public.friends_enable(p_name text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c text; uid uuid:=auth.uid(); a text:='ABCDEFGHJKMNPQRSTUVWXYZ23456789'; b bytea; i int;
begin
  if uid is null then raise exception 'not_signed_in'; end if;
  select code into c from friend_profiles where user_id=uid;
  if c is not null then return c; end if;
  loop
    b:=extensions.gen_random_bytes(6); c:='';
    for i in 0..5 loop c:=c||substr(a,(get_byte(b,i)%length(a))+1,1); end loop;
    begin insert into friend_profiles(user_id,code,name) values(uid,c,left(coalesce(p_name,''),40)); exit;
    exception when unique_violation then end;
  end loop;
  return c;
end $function$;

CREATE OR REPLACE FUNCTION public.friends_disable()
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  update friend_duels set status='cancelled' where (a=auth.uid() or b=auth.uid()) and status='pending';
  update wod_shares set status='declined' where (a=auth.uid() or b=auth.uid()) and status='pending';
  delete from friend_reactions where from_user=auth.uid() or to_user=auth.uid();
  delete from friend_requests where from_user=auth.uid() or to_user=auth.uid();
  delete from friendships where user_id=auth.uid() or friend_id=auth.uid();
  delete from friend_profiles where user_id=auth.uid() $function$;

CREATE OR REPLACE FUNCTION public.friends_me()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((select jsonb_build_object('code',code,'name',name) from friend_profiles where user_id=auth.uid()),'{}'::jsonb) $function$;

CREATE OR REPLACE FUNCTION public.friends_publish(p_name text, p_stats jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare st jsonb; uid uuid:=auth.uid(); lst jsonb:='[]'::jsonb; e jsonb; n int:=0;
begin
  if jsonb_typeof(p_stats->'last')='array' then
    for e in select * from jsonb_array_elements(p_stats->'last') loop
      exit when n>=6;
      if jsonb_typeof(e)='object' then
        lst:=lst||jsonb_build_array(jsonb_build_object('id',left(coalesce(e->>'id',''),40),'d',left(coalesce(e->>'d',''),10),'t',left(coalesce(e->>'t',''),60),'r',left(coalesce(e->>'r',''),30),'ty',left(coalesce(e->>'ty',''),12)));
        n:=n+1;
      end if;
    end loop;
  end if;
  st:=jsonb_build_object('week',coalesce((p_stats->>'week')::int,0),'month',coalesce((p_stats->>'month')::int,0),'streak',coalesce((p_stats->>'streak')::int,0),
    'kg',coalesce((p_stats->>'kg')::int,0),'ch',coalesce((p_stats->>'ch')::int,0),'mkg',coalesce((p_stats->>'mkg')::int,0),'mch',coalesce((p_stats->>'mch')::int,0),
    'mpr',coalesce((p_stats->>'mpr')::int,0),'tot',coalesce((p_stats->>'tot')::int,0),'bd',coalesce((p_stats->>'bd')::int,0),
    'pl',coalesce((p_stats->>'pl')::int,0),'pk',left(coalesce(p_stats->>'pk',''),10),'pn',left(coalesce(p_stats->>'pn',''),20),
    'wk',left(coalesce(p_stats->>'wk',''),10),'mo',left(coalesce(p_stats->>'mo',''),7),'last',lst);
  update friend_profiles set name=left(coalesce(p_name,''),40),stats=st,updated_at=now() where user_id=uid;
  if (st->>'wk') ~ '^\d{4}-\d{2}-\d{2}$' then
    update friend_duels set a_score=case when kind='days' then (st->>'week')::int else (st->>'kg')::int end where a=uid and status='accepted' and kind in ('days','kg') and wk=(st->>'wk')::date;
    update friend_duels set b_score=case when kind='days' then (st->>'week')::int else (st->>'kg')::int end where b=uid and status='accepted' and kind in ('days','kg') and wk=(st->>'wk')::date;
  end if;
end $function$;

CREATE OR REPLACE FUNCTION public.friends_board()
 RETURNS TABLE(user_id uuid, name text, stats jsonb, is_me boolean, updated_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select p.user_id,p.name,p.stats,p.user_id=auth.uid(),p.updated_at from friend_profiles p
  where p.user_id=auth.uid() or p.user_id in (select f.friend_id from friendships f where f.user_id=auth.uid()) $function$;

CREATE OR REPLACE FUNCTION public.friends_remove(p_friend uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  delete from friendships where (user_id=auth.uid() and friend_id=p_friend) or (user_id=p_friend and friend_id=auth.uid()) $function$;

CREATE OR REPLACE FUNCTION public.friend_request(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid:=auth.uid(); fid uuid; fname text;
begin
  if uid is null or not exists(select 1 from friend_profiles where user_id=uid) then raise exception 'not_enabled'; end if;
  select user_id,name into fid,fname from friend_profiles where code=upper(trim(p_code));
  if fid is null or fid=uid then raise exception 'not_found'; end if;
  if exists(select 1 from friendships where user_id=uid and friend_id=fid) then return jsonb_build_object('name',fname,'status','already'); end if;
  if exists(select 1 from friend_requests where from_user=fid and to_user=uid) then
    delete from friend_requests where (from_user=fid and to_user=uid) or (from_user=uid and to_user=fid);
    insert into friendships(user_id,friend_id) values(uid,fid),(fid,uid) on conflict do nothing;
    return jsonb_build_object('name',fname,'status','accepted'); end if;
  if (select count(*) from friend_requests where from_user=uid)>=30 then raise exception 'too_many'; end if;
  insert into friend_requests(from_user,to_user) values(uid,fid) on conflict do nothing;
  return jsonb_build_object('name',fname,'status','sent');
end $function$;

-- Versión antigua (la app usa friend_request). Se conserva por compatibilidad.
CREATE OR REPLACE FUNCTION public.friends_add(p_code text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r jsonb;
begin
  r:=friend_request(p_code);
  return r->>'name';
end $function$;

CREATE OR REPLACE FUNCTION public.friend_requests_list()
 RETURNS TABLE(user_id uuid, name text, incoming boolean, created_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select r.from_user,coalesce(p.name,''),true,r.created_at from friend_requests r left join friend_profiles p on p.user_id=r.from_user where r.to_user=auth.uid()
  union all
  select r.to_user,coalesce(p.name,''),false,r.created_at from friend_requests r left join friend_profiles p on p.user_id=r.to_user where r.from_user=auth.uid()
  order by 4 desc $function$;

CREATE OR REPLACE FUNCTION public.friend_answer(p_from uuid, p_accept boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid:=auth.uid();
begin
  if uid is null then raise exception 'not_signed_in'; end if;
  if not exists(select 1 from friend_requests where from_user=p_from and to_user=uid) then raise exception 'not_found'; end if;
  delete from friend_requests where (from_user=p_from and to_user=uid) or (from_user=uid and to_user=p_from);
  if p_accept and exists(select 1 from friend_profiles where user_id=uid) then
    insert into friendships(user_id,friend_id) values(uid,p_from),(p_from,uid) on conflict do nothing; end if;
end $function$;

CREATE OR REPLACE FUNCTION public.friend_cancel(p_to uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  delete from friend_requests where from_user=auth.uid() and to_user=p_to $function$;

CREATE OR REPLACE FUNCTION public.react_list()
 RETURNS TABLE(from_user uuid, from_name text, to_user uuid, wid text, emoji text, created_at timestamp with time zone, mine boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select r.from_user,coalesce(p.name,''),r.to_user,r.wid,r.emoji,r.created_at,r.from_user=auth.uid()
  from friend_reactions r left join friend_profiles p on p.user_id=r.from_user
  where (r.to_user=auth.uid() or r.from_user=auth.uid()) and r.created_at>now()-interval '60 days'
  order by r.created_at desc limit 300 $function$;

CREATE OR REPLACE FUNCTION public.react_set(p_to uuid, p_wid text, p_emoji text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid:=auth.uid();
begin
  if uid is null then raise exception 'not_signed_in'; end if;
  if not exists(select 1 from friendships where user_id=uid and friend_id=p_to) then raise exception 'not_friend'; end if;
  if p_emoji is null or p_emoji='' then
    delete from friend_reactions where from_user=uid and to_user=p_to and wid=p_wid;
  else
    insert into friend_reactions(from_user,to_user,wid,emoji) values(uid,p_to,left(p_wid,40),p_emoji)
    on conflict(from_user,to_user,wid) do update set emoji=excluded.emoji,created_at=now();
  end if;
end $function$;

-- ───────────────────────── Funciones: retos y ánimos entre amigos ─────────────────────────
-- Versión antigua (solo días y kilos). La app usa duel_create2 y duel_list2.
CREATE OR REPLACE FUNCTION public.duel_create(p_friend uuid, p_kind text, p_stake integer)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid:=auth.uid(); w date:=madrid_monday(); nid uuid;
begin
  if uid is null then raise exception 'not_signed_in'; end if;
  if not exists(select 1 from friendships where user_id=uid and friend_id=p_friend) then raise exception 'not_friend'; end if;
  if exists(select 1 from friend_duels where wk=w and status in ('pending','accepted') and ((a=uid and b=p_friend) or (a=p_friend and b=uid))) then raise exception 'already'; end if;
  insert into friend_duels(a,b,kind,stake,wk) values(uid,p_friend,p_kind,p_stake,w) returning id into nid;
  return nid;
end $function$;

CREATE OR REPLACE FUNCTION public.duel_create2(p_friend uuid, p_kind text, p_stake integer, p_ex text DEFAULT NULL::text, p_mode text DEFAULT 'vs'::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid:=auth.uid(); w date:=madrid_monday(); nid uuid; x text:=nullif(left(trim(coalesce(p_ex,'')),60),''); m text:=coalesce(p_mode,'vs');
begin
  if uid is null then raise exception 'not_signed_in'; end if;
  if not exists(select 1 from friendships where user_id=uid and friend_id=p_friend) then raise exception 'not_friend'; end if;
  if p_kind<>'ex' then x:=null; m:='vs'; end if;
  if m='team' then p_stake:=0; end if;
  if exists(select 1 from friend_duels where wk=w and status in ('pending','accepted') and ((a=uid and b=p_friend) or (a=p_friend and b=uid))
            and kind=p_kind and coalesce(lower(ex),'')=coalesce(lower(x),'')) then raise exception 'already'; end if;
  if (select count(*) from friend_duels where wk=w and status in ('pending','accepted') and ((a=uid and b=p_friend) or (a=p_friend and b=uid)))>=3 then raise exception 'too_many'; end if;
  insert into friend_duels(a,b,kind,stake,wk,ex,mode) values(uid,p_friend,p_kind,p_stake,w,x,m) returning id into nid;
  return nid;
end $function$;

CREATE OR REPLACE FUNCTION public.duel_answer(p_id uuid, p_accept boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  update friend_duels set status=case when p_accept then 'accepted' else 'declined' end
   where id=p_id and b=auth.uid() and status='pending' and wk=madrid_monday();
  if not found then raise exception 'not_found'; end if;
  if p_accept then
    update friend_duels d set a_score=coalesce(case when d.kind='days' then (fa.stats->>'week')::int else (fa.stats->>'kg')::int end,0)
      from friend_profiles fa where d.id=p_id and d.kind in ('days','kg') and fa.user_id=d.a and fa.stats->>'wk'=d.wk::text;
    update friend_duels d set b_score=coalesce(case when d.kind='days' then (fb.stats->>'week')::int else (fb.stats->>'kg')::int end,0)
      from friend_profiles fb where d.id=p_id and d.kind in ('days','kg') and fb.user_id=d.b and fb.stats->>'wk'=d.wk::text;
  end if;
end $function$;

CREATE OR REPLACE FUNCTION public.duel_cancel(p_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  update friend_duels set status='cancelled' where id=p_id and a=auth.uid() and status='pending' $function$;

CREATE OR REPLACE FUNCTION public.duel_score(p_id uuid, p_score integer)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  update friend_duels set a_score=case when a=auth.uid() then greatest(0,least(p_score,1000000)) else a_score end,
                          b_score=case when b=auth.uid() then greatest(0,least(p_score,1000000)) else b_score end
   where id=p_id and kind='ex' and status='accepted' and wk=madrid_monday() and (a=auth.uid() or b=auth.uid()) $function$;

-- Versión antigua de duel_list2. Se conserva por compatibilidad.
CREATE OR REPLACE FUNCTION public.duel_list()
 RETURNS TABLE(id uuid, kind text, stake integer, wk date, status text, mine boolean, my_score integer, their_score integer, friend_id uuid, friend_name text, created_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select d.id,d.kind,d.stake,d.wk,d.status,d.a=auth.uid(),
    case when d.a=auth.uid() then d.a_score else d.b_score end,
    case when d.a=auth.uid() then d.b_score else d.a_score end,
    case when d.a=auth.uid() then d.b else d.a end,
    coalesce(p.name,''),d.created_at
  from friend_duels d left join friend_profiles p on p.user_id=case when d.a=auth.uid() then d.b else d.a end
  where (d.a=auth.uid() or d.b=auth.uid()) and d.wk>=madrid_monday()-56 and d.kind in ('days','kg') and d.stake>0
  order by d.wk desc,d.created_at desc $function$;

CREATE OR REPLACE FUNCTION public.duel_list2()
 RETURNS TABLE(id uuid, kind text, stake integer, wk date, status text, mine boolean, my_score integer, their_score integer, friend_id uuid, friend_name text, created_at timestamp with time zone, ex text, mode text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select d.id,d.kind,d.stake,d.wk,d.status,d.a=auth.uid(),
    case when d.a=auth.uid() then d.a_score else d.b_score end,
    case when d.a=auth.uid() then d.b_score else d.a_score end,
    case when d.a=auth.uid() then d.b else d.a end,
    coalesce(p.name,''),d.created_at,d.ex,d.mode
  from friend_duels d left join friend_profiles p on p.user_id=case when d.a=auth.uid() then d.b else d.a end
  where (d.a=auth.uid() or d.b=auth.uid()) and d.wk>=madrid_monday()-56
  order by d.wk desc,d.created_at desc $function$;

CREATE OR REPLACE FUNCTION public.nudge_send(p_to uuid, p_msg text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid:=auth.uid();
begin
  if uid is null then raise exception 'not_signed_in'; end if;
  if not exists(select 1 from friendships where user_id=uid and friend_id=p_to) then raise exception 'not_friend'; end if;
  if exists(select 1 from friend_nudges where from_user=uid and to_user=p_to and created_at>now()-interval '20 hours') then raise exception 'too_soon'; end if;
  insert into friend_nudges(from_user,to_user,msg) values(uid,p_to,left(coalesce(nullif(trim(p_msg),''),'¡Vamos a entrenar!'),80));
end $function$;

CREATE OR REPLACE FUNCTION public.nudge_inbox()
 RETURNS TABLE(id uuid, from_user uuid, from_name text, msg text, created_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select n.id,n.from_user,coalesce(p.name,''),n.msg,n.created_at from friend_nudges n left join friend_profiles p on p.user_id=n.from_user
  where n.to_user=auth.uid() and n.seen_at is null and n.created_at>now()-interval '7 days' order by n.created_at desc limit 10 $function$;

CREATE OR REPLACE FUNCTION public.nudge_seen(p_ids uuid[])
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  update friend_nudges set seen_at=now() where to_user=auth.uid() and id=any(p_ids) and seen_at is null $function$;

CREATE OR REPLACE FUNCTION public.nudge_sent()
 RETURNS TABLE(to_user uuid, created_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select to_user,max(created_at) from friend_nudges where from_user=auth.uid() and created_at>now()-interval '20 hours' group by to_user $function$;

-- ───────────────────────── Funciones: WODs compartidos ─────────────────────────
CREATE OR REPLACE FUNCTION public.share_send(p_to uuid, p_wod jsonb, p_res text, p_score numeric, p_lower boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid:=auth.uid(); nid uuid;
begin
  if uid is null then raise exception 'not_signed_in'; end if;
  if not exists(select 1 from friendships where user_id=uid and friend_id=p_to) then raise exception 'not_friend'; end if;
  if length(p_wod::text)>4000 then raise exception 'too_big'; end if;
  if (select count(*) from wod_shares where a=uid and created_at>now()-interval '1 day')>=20 then raise exception 'too_many'; end if;
  insert into wod_shares(a,b,wod,lower_better,a_res,a_score) values(uid,p_to,p_wod,coalesce(p_lower,true),left(coalesce(p_res,''),30),p_score) returning id into nid;
  return nid;
end $function$;

CREATE OR REPLACE FUNCTION public.share_answer(p_id uuid, p_res text, p_score numeric)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  update wod_shares set b_res=left(coalesce(p_res,''),30),b_score=p_score,status='done',done_at=now()
   where id=p_id and b=auth.uid() and status='pending';
  if not found then raise exception 'not_found'; end if;
end $function$;

CREATE OR REPLACE FUNCTION public.share_decline(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  update wod_shares set status='declined' where id=p_id and (b=auth.uid() or a=auth.uid()) and status='pending';
end $function$;

CREATE OR REPLACE FUNCTION public.share_list()
 RETURNS TABLE(id uuid, mine boolean, friend_id uuid, friend_name text, wod jsonb, lower_better boolean, my_res text, my_score numeric, their_res text, their_score numeric, status text, created_at timestamp with time zone, done_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select s.id,s.a=auth.uid(),case when s.a=auth.uid() then s.b else s.a end,coalesce(p.name,''),s.wod,s.lower_better,
    case when s.a=auth.uid() then s.a_res else s.b_res end,case when s.a=auth.uid() then s.a_score else s.b_score end,
    case when s.a=auth.uid() then s.b_res else s.a_res end,case when s.a=auth.uid() then s.b_score else s.a_score end,
    s.status,s.created_at,s.done_at
  from wod_shares s left join friend_profiles p on p.user_id=case when s.a=auth.uid() then s.b else s.a end
  where (s.a=auth.uid() or s.b=auth.uid()) and s.created_at>now()-interval '60 days'
  order by s.created_at desc limit 60 $function$;

-- ───────────────────────── Funciones: grupos cooperativos ─────────────────────────
CREATE OR REPLACE FUNCTION public.coop_create(p_name text, p_me text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid:=auth.uid(); gid uuid; c text; abc text:='ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; i int;
begin
  if uid is null then raise exception 'not_signed_in'; end if;
  if coalesce(trim(p_name),'')='' then raise exception 'bad'; end if;
  if (select count(*) from coop_members where user_id=uid)>=10 then raise exception 'too_many'; end if;
  loop
    c:='';
    for i in 1..6 loop c:=c||substr(abc,1+floor(random()*length(abc))::int,1); end loop;
    exit when not exists(select 1 from coop_groups where code=c);
  end loop;
  insert into coop_groups(name,code,owner) values(left(trim(p_name),40),c,uid) returning id into gid;
  insert into coop_members(group_id,user_id,name) values(gid,uid,left(coalesce(p_me,''),40));
  return jsonb_build_object('id',gid,'code',c);
end $function$;

CREATE OR REPLACE FUNCTION public.coop_join(p_code text, p_me text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid:=auth.uid(); gid uuid; gname text;
begin
  if uid is null then raise exception 'not_signed_in'; end if;
  select id,name into gid,gname from coop_groups where code=upper(trim(p_code));
  if gid is null then raise exception 'not_found'; end if;
  if (select count(*) from coop_members where group_id=gid)>=30 then raise exception 'full'; end if;
  if (select count(*) from coop_members where user_id=uid)>=10 then raise exception 'too_many'; end if;
  insert into coop_members(group_id,user_id,name) values(gid,uid,left(coalesce(p_me,''),40)) on conflict do nothing;
  return gname;
end $function$;

CREATE OR REPLACE FUNCTION public.coop_leave(p_group uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid:=auth.uid();
begin
  delete from coop_events where group_id=p_group and user_id=uid;
  delete from coop_days where group_id=p_group and user_id=uid;
  delete from coop_members where group_id=p_group and user_id=uid;
  delete from coop_groups g where g.id=p_group and not exists(select 1 from coop_members m where m.group_id=g.id);
end $function$;

CREATE OR REPLACE FUNCTION public.coop_list()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',g.id,'name',g.name,'code',g.code,'owner',g.owner=auth.uid(),
    'members',(select coalesce(jsonb_agg(m.name order by m.joined_at),'[]'::jsonb) from coop_members m where m.group_id=g.id)
  ) order by g.created_at),'[]'::jsonb)
  from coop_groups g where g.id in (select group_id from coop_members where user_id=auth.uid()) $function$;

CREATE OR REPLACE FUNCTION public.coop_post(p_group uuid, p_kind text, p_text text, p_key text, p_me text, p_amt numeric DEFAULT NULL::numeric)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid:=auth.uid();
begin
  if not exists(select 1 from coop_members where group_id=p_group and user_id=uid) then raise exception 'not_member'; end if;
  update coop_members set name=left(coalesce(p_me,''),40) where group_id=p_group and user_id=uid and coalesce(p_me,'')<>'';
  if (select count(*) from coop_events where group_id=p_group and user_id=uid and created_at>now()-interval '1 day')>=20 then raise exception 'too_many'; end if;
  insert into coop_events(group_id,user_id,kind,text,ekey,amt)
    values(p_group,uid,left(coalesce(p_kind,'other'),12),left(p_text,120),left(p_key,60),case when p_amt>0 and p_amt<1000 then p_amt end)
    on conflict do nothing;
end $function$;

CREATE OR REPLACE FUNCTION public.coop_unpost(p_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  delete from coop_events where id=p_id and user_id=auth.uid() $function$;

CREATE OR REPLACE FUNCTION public.coop_feed(p_group uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not exists(select 1 from coop_members where group_id=p_group and user_id=auth.uid()) then raise exception 'not_member'; end if;
  return coalesce((select jsonb_agg(x) from (
    select jsonb_build_object('id',e.id,'uid',e.user_id,'name',coalesce(nullif(m.name,''),'Alguien'),'kind',e.kind,'text',e.text,'at',e.created_at,'mine',e.user_id=auth.uid()) x
    from coop_events e left join coop_members m on m.group_id=e.group_id and m.user_id=e.user_id
    where e.group_id=p_group and e.created_at>now()-interval '30 days'
    order by e.created_at desc limit 60) t),'[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.coop_days_sync(p_group uuid, p_rows jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid:=auth.uid(); t date:=(now() at time zone 'Europe/Madrid')::date;
begin
  if not exists(select 1 from coop_members where group_id=p_group and user_id=uid) then raise exception 'not_member'; end if;
  if jsonb_typeof(p_rows)<>'array' or jsonb_array_length(p_rows)>200 then raise exception 'bad'; end if;
  delete from coop_days where group_id=p_group and user_id=uid and day>=t-62;
  insert into coop_days(group_id,user_id,day,kind,n)
    select p_group,uid,r.d,r.kind,least(greatest(r.n,1),20)
    from jsonb_to_recordset(p_rows) as r(d date,kind text,n int)
    where r.kind in ('cf','gym') and r.d between t-60 and t
    on conflict do nothing;
end $function$;

CREATE OR REPLACE FUNCTION public.coop_garden(p_group uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid:=auth.uid(); t date:=(now() at time zone 'Europe/Madrid')::date; r jsonb;
begin
  if not exists(select 1 from coop_members where group_id=p_group and user_id=uid) then raise exception 'not_member'; end if;
  with u as (
    select user_id,day,n from coop_days where group_id=p_group and day>t-28
    union all
    select user_id,day,1 from coop_events where group_id=p_group and day>t-28 and kind in ('run','bike','swim','walk','yoga','other')
  ), pd as (select user_id,day,least(sum(n),2) n from u group by 1,2)
  select jsonb_build_object(
    'members',(select count(*) from coop_members where group_id=p_group),
    'w1',(select coalesce(sum(n),0) from pd where day>t-7),
    'w2',(select coalesce(sum(n),0) from pd where day>t-14 and day<=t-7),
    'm28',(select coalesce(sum(n),0) from pd),
    'active7',(select count(distinct user_id) from pd where day>t-7),
    'mine7',(select coalesce(sum(n),0) from pd where day>t-7 and user_id=uid),
    'days',(select coalesce(jsonb_agg(jsonb_build_object('d',d,'n',n) order by d),'[]'::jsonb) from (select day d,sum(n) n from pd group by day) z)
  ) into r;
  return r;
end $function$;

-- Ayuda interna de coop_chals (solo service_role).
CREATE OR REPLACE FUNCTION public.coop_units(p_group uuid)
 RETURNS TABLE(cid uuid, user_id uuid, day date, kind text, n integer, km numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select c.id,d.user_id,d.day,d.kind,d.n,0::numeric
    from coop_challenges c join coop_days d on d.group_id=c.group_id and d.day between c.starts and c.ends
    where c.group_id=p_group
  union all
  select c.id,e.user_id,e.day,e.kind,1,case when e.kind in ('run','bike','walk') then coalesce(e.amt,0) else 0 end
    from coop_challenges c join coop_events e on e.group_id=c.group_id and e.day between c.starts and c.ends
      and e.kind in ('run','bike','swim','walk','yoga','other')
    where c.group_id=p_group $function$;

CREATE OR REPLACE FUNCTION public.coop_chals(p_group uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid:=auth.uid(); t date:=(now() at time zone 'Europe/Madrid')::date; res jsonb;
begin
  if not exists(select 1 from coop_members where group_id=p_group and user_id=uid) then raise exception 'not_member'; end if;
  select coalesce(jsonb_agg(r order by r->>'starts' desc),'[]'::jsonb) into res from (
    with u as (select * from coop_units(p_group)),
    perday as (select cid,user_id,day,least(sum(n),2) n from u group by 1,2,3),
    peruser as (select cid,user_id,sum(n)::int n from perday group by 1,2)
    select jsonb_build_object('id',c.id,'title',c.title,'kind',c.kind,'target',c.target,'starts',c.starts,'ends',c.ends,
      'own',c.created_by=uid,
      'members',(select count(*) from coop_members where group_id=p_group),
      'sessions',(select coalesce(sum(n),0) from peruser where cid=c.id),
      'reached',(select count(*) from peruser where cid=c.id and n>=c.target),
      'active',(select count(*) from peruser where cid=c.id),
      'mine',(select coalesce(max(n),0) from peruser where cid=c.id and user_id=uid),
      'km',(select coalesce(sum(km),0) from u where cid=c.id),
      'kinds',(select count(distinct kind) from u where cid=c.id)) r
    from coop_challenges c where c.group_id=p_group and c.ends>=t-14) q;
  return res;
end $function$;

CREATE OR REPLACE FUNCTION public.coop_chal_create(p_group uuid, p_title text, p_kind text, p_target integer, p_days integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid:=auth.uid(); t date:=(now() at time zone 'Europe/Madrid')::date; cid uuid; ti text:=left(trim(coalesce(p_title,'')),60);
begin
  if not exists(select 1 from coop_members where group_id=p_group and user_id=uid) then raise exception 'not_member'; end if;
  if ti='' or p_kind not in ('total','each','km','variety') or p_target not between 1 and 500 or p_days not in (7,14,30) then raise exception 'bad'; end if;
  if (select count(*) from coop_challenges where group_id=p_group and ends>=t)>=3 then raise exception 'too_many'; end if;
  insert into coop_challenges(group_id,title,kind,target,starts,ends,created_by) values(p_group,ti,p_kind,p_target,t,t+p_days-1,uid) returning id into cid;
  insert into coop_events(group_id,user_id,kind,text,ekey) values(p_group,uid,'hito',left('ha lanzado el reto «'||ti||'»',120),'chal-'||cid) on conflict do nothing;
end $function$;

CREATE OR REPLACE FUNCTION public.coop_chal_delete(p_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  delete from coop_challenges c where c.id=p_id and (c.created_by=auth.uid() or exists(select 1 from coop_groups g where g.id=c.group_id and g.owner=auth.uid())) $function$;

-- ───────────────────────── Funciones: avisos (push) ─────────────────────────
CREATE OR REPLACE FUNCTION public.push_pub_key()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'app_private'
AS $function$
  select v from app_private.settings where k='vapid_pub' $function$;

-- Devuelve TODOS los ajustes privados (incluidos secretos): solo service_role. No dar permiso a authenticated.
CREATE OR REPLACE FUNCTION public.push_config()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'app_private'
AS $function$
  select jsonb_object_agg(k,v) from app_private.settings $function$;

CREATE OR REPLACE FUNCTION public.push_drop(p_endpoint text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ delete from push_subs where endpoint=p_endpoint $function$;

CREATE OR REPLACE FUNCTION public.push_due()
 RETURNS TABLE(user_id uuid, endpoint text, p256dh text, auth text, title text, body text, kind text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record; t date:=(now() at time zone 'Europe/Madrid')::date; h int:=extract(hour from now() at time zone 'Europe/Madrid');
  dow int:=extract(isodow from t); mon date:=t-((extract(isodow from t)::int)-1);
  lastd date; idle int; goal int; done int; ttl text; bdy text; k text; today_done boolean;
begin
  for r in select p.* from push_prefs p where p.enabled and p.hour=h and exists(select 1 from push_subs s where s.user_id=p.user_id) loop
    ttl:=null;
    select max((d.data->>'date')::date) into lastd from docs d where d.user_id=r.user_id and d.id<>'_profile' and (d.data->>'date') ~ '^\d{4}-\d{2}-\d{2}$';
    today_done:=lastd is not null and lastd>=t;
    /* Días fijos de entreno: aviso si hoy es uno de tus días y aún no has apuntado nada */
    if dow = any(coalesce(r.days,'{}')) and not today_done then
      k:='plan';ttl:='Hoy toca entrenar 💪';
      bdy:=(array['Es uno de tus días de entreno. Tu mascota ya está calentando.','Hoy es día de entreno. El hierro no se levanta solo.','Tu yo de mañana te lo va a agradecer. ¡A por ello!','Día de entreno: apúntalo en TochiNuri cuando acabes.'])[1+(extract(doy from t)::int % 4)];
    end if;
    /* Racha: sábado si faltan 2 o más, domingo si falta alguno */
    if ttl is null and r.streak and dow in (6,7) then
      select coalesce((select coalesce(g->>'goal',g->>'n')::int from docs d, jsonb_array_elements(coalesce(d.data->'goals','[]'::jsonb)) g
        where d.user_id=r.user_id and d.id='_profile' and (g->>'from')::date<=mon order by (g->>'from') desc limit 1),0) into goal;
      select count(distinct (d.data->>'date')) into done from docs d where d.user_id=r.user_id and d.id<>'_profile' and (d.data->>'date') between mon::text and t::text;
      if goal>0 and done<goal and (dow=7 or goal-done>=2) then
        k:='streak';ttl:=case when dow=7 then '¡Último día del reto semanal!' else 'Tu racha te necesita 🔥' end;
        bdy:='Llevas '||done||' de '||goal||' días esta semana. '||case when dow=7 then 'Entrena hoy para no perder la racha.' else 'Te quedan dos días para cumplirlo.' end;
      end if;
    end if;
    if ttl is null and lastd is not null then
      idle:=t-lastd;
      if idle=r.idle_days or idle=r.idle_days+3 or idle=r.idle_days+7 then
        k:='idle';ttl:='Llevas '||idle||' días sin entrenar';bdy:='El hierro no se levanta solo. ¿Hoy toca? 💪';
      end if;
    end if;
    if ttl is not null then
      begin insert into push_log values(r.user_id,t,k);
        return query select s.user_id,s.endpoint,s.p256dh,s.auth,ttl,bdy,k from push_subs s where s.user_id=r.user_id;
      exception when unique_violation then null; end;
    end if;
  end loop;
end $function$;

-- Lo ejecuta pg_cron cada hora: llama a la función Edge push-reminders con el secreto guardado en app_private.settings.
CREATE OR REPLACE FUNCTION app_private.run_push()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app_private'
AS $function$
begin
  perform net.http_post(url:='https://oystbpatrbppgbpeqjqp.supabase.co/functions/v1/push-reminders',
    headers:=jsonb_build_object('Content-Type','application/json','x-cron-secret',(select v from app_private.settings where k='cron_secret')),
    body:='{}'::jsonb, timeout_milliseconds:=20000);
end $function$;

-- ───────────────────────── Permisos de las funciones ─────────────────────────
-- Estado real: ninguna función SECURITY DEFINER es ejecutable por "anon"; las de la app solo por usuarios con sesión.
do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as sig, p.proname
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prosecdef
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname in ('coop_units','push_config','push_drop','push_due') then
      execute format('grant execute on function %s to service_role', f.sig);   -- solo la función Edge / el servidor
    else
      execute format('grant execute on function %s to authenticated, service_role', f.sig);
    end if;
  end loop;
end $$;
-- is_admin() y madrid_monday() no son SECURITY DEFINER: las usan las políticas y mantienen su permiso por defecto.
revoke all on function app_private.run_push() from public, anon, authenticated;

-- ───────────────────────── Tarea programada (cada hora, minuto 2) ─────────────────────────
-- Se crea una sola vez; si ya existe, no se duplica.
select cron.schedule('tochinuri-push', '2 * * * *', $cron$select app_private.run_push()$cron$)
where not exists (select 1 from cron.job where jobname = 'tochinuri-push');
