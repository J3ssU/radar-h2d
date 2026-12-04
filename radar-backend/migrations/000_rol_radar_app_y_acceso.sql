-- Rol de la aplicación, usuarios del sistema y permisos. Reconstruido desde Supabase el 2026-12-03.
-- Idempotente: se puede ejecutar sobre un proyecto nuevo o sobre el actual sin cambiar nada.
-- Requiere el esquema auth de Supabase (auth.users). Ejecutar ANTES de 001 y 002b.
-- La contraseña del rol NO va aquí. Después de correrlo: alter role radar_app with password '...';

create schema if not exists radar;

do $$ begin
  if not exists (select from pg_roles where rolname = 'radar_app') then
    create role radar_app login nosuperuser nocreatedb nocreaterole nobypassrls noinherit;
  end if;
end $$;
grant usage on schema radar to radar_app;

create table if not exists radar.usuarios (
  user_id uuid primary key references auth.users(id),
  email text not null unique,
  rol text not null check (rol in ('admin','cobrador','lector')),
  activo boolean not null default true,
  actualizado_en timestamptz not null default now()
);
create table if not exists radar.historial_permisos (
  id bigint generated always as identity primary key,
  actor_id uuid not null,
  usuario_id uuid not null,
  anterior jsonb,
  nuevo jsonb not null,
  creado_en timestamptz not null default now()
);
alter table radar.usuarios enable row level security;
alter table radar.historial_permisos enable row level security;

create or replace function radar.usuario_actual() returns uuid
language sql stable set search_path to ''
as $$ select (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')::uuid $$;

create or replace function radar.rol_actual() returns text
language sql stable security definer set search_path to ''
as $$ select rol from radar.usuarios where user_id = radar.usuario_actual() and activo $$;

create or replace function radar.asignar_acceso(p_email text, p_rol text, p_activo boolean) returns void
language plpgsql security definer set search_path to ''
as $function$
declare destino uuid; previo jsonb;
begin
  -- Serializa cambios para impedir que dos administradores desactiven al último a la vez.
  perform pg_advisory_xact_lock(72849201);
  if radar.rol_actual() is distinct from 'admin' then
    raise exception 'Solo un administrador puede gestionar permisos' using errcode = '42501';
  end if;
  if p_rol is null or p_rol not in ('admin','cobrador','lector') or p_activo is null then
    raise exception 'Rol o estado no válido' using errcode = '22023';
  end if;
  select id into destino from auth.users where lower(email) = lower(trim(p_email)) and email_confirmed_at is not null;
  if destino is null then
    raise exception 'Primero crea y confirma esta cuenta en Supabase Authentication' using errcode = '22023';
  end if;
  select to_jsonb(u) into previo from radar.usuarios u where user_id = destino;
  if previo->>'rol' = 'admin' and (previo->>'activo')::boolean and (p_rol <> 'admin' or not p_activo)
     and not exists (select from radar.usuarios where rol = 'admin' and activo and user_id <> destino) then
    raise exception 'Debe quedar al menos un administrador activo' using errcode = '22023';
  end if;
  insert into radar.usuarios(user_id,email,rol,activo) values(destino,lower(trim(p_email)),p_rol,p_activo)
    on conflict(user_id) do update set email = excluded.email, rol = excluded.rol, activo = excluded.activo, actualizado_en = now();
  insert into radar.historial_permisos(actor_id,usuario_id,anterior,nuevo)
    values(radar.usuario_actual(),destino,previo,jsonb_build_object('email',lower(trim(p_email)),'rol',p_rol,'activo',p_activo));
end $function$;

revoke all on function radar.usuario_actual(), radar.rol_actual(), radar.asignar_acceso(text,text,boolean) from public;
grant execute on function radar.usuario_actual(), radar.rol_actual(), radar.asignar_acceso(text,text,boolean) to radar_app;

revoke all on radar.usuarios, radar.historial_permisos from radar_app;
grant select on radar.usuarios, radar.historial_permisos to radar_app;

do $$ begin
  if not exists (select from pg_policies where schemaname='radar' and tablename='usuarios' and policyname='usuarios_lectura') then
    create policy usuarios_lectura on radar.usuarios for select to radar_app
      using (user_id = radar.usuario_actual() or (select radar.rol_actual()) = 'admin');
  end if;
  if not exists (select from pg_policies where schemaname='radar' and tablename='historial_permisos' and policyname='permisos_lectura') then
    create policy permisos_lectura on radar.historial_permisos for select to radar_app
      using ((select radar.rol_actual()) = 'admin');
  end if;
end $$;
