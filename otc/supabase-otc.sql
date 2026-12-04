-- =====================================================================
-- Torneo de Tenis OTC (Oriente Tenis Club) · Modo organizador en Vercel
-- Ejecuta este archivo UNA vez en Supabase → SQL Editor → New query → Run.
-- Es independiente de la Copa Gigante del Hogar: usa sus propias tablas
-- (otc_estado y otc_organizadores), así los organizadores de un torneo
-- no pueden editar el otro.
-- =====================================================================

-- 1) Organizadores autorizados (por correo)
create table if not exists public.otc_organizadores (
  email  text primary key,
  creado timestamptz not null default now()
);
alter table public.otc_organizadores enable row level security;
-- Sin políticas: nadie la lee ni la cambia desde la página.
-- Se administra solo desde el panel de Supabase (Table Editor o SQL).

-- ¿El usuario con sesión iniciada es organizador del OTC?
create or replace function public.otc_es_organizador()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.otc_organizadores o
    where lower(o.email) = lower(coalesce(auth.jwt() ->> 'email', ''))
  );
$$;
grant execute on function public.otc_es_organizador() to anon, authenticated;

-- 2) Estado del torneo: una fila con todo el torneo en JSON
--    (grupos, programación, marcadores, ranking, datos generales).
create table if not exists public.otc_estado (
  id          text primary key,
  estado      jsonb not null,
  rev         bigint not null default 1,
  actualizado timestamptz not null default now()
);
alter table public.otc_estado enable row level security;

drop policy if exists "otc_estado: lectura publica" on public.otc_estado;
create policy "otc_estado: lectura publica" on public.otc_estado
  for select using (true);

drop policy if exists "otc_estado: organizadores crean" on public.otc_estado;
create policy "otc_estado: organizadores crean" on public.otc_estado
  for insert to authenticated
  with check (public.otc_es_organizador());

drop policy if exists "otc_estado: organizadores editan" on public.otc_estado;
create policy "otc_estado: organizadores editan" on public.otc_estado
  for update to authenticated
  using (public.otc_es_organizador())
  with check (public.otc_es_organizador());

-- Cada publicación sube la revisión: si dos organizadores publican a la vez,
-- el segundo recibe un aviso en lugar de borrar los cambios del primero.
create or replace function public.otc_estado_rev() returns trigger
language plpgsql as $$
begin
  new.rev := old.rev + 1;
  new.actualizado := now();
  return new;
end $$;
drop trigger if exists otc_estado_rev on public.otc_estado;
create trigger otc_estado_rev before update on public.otc_estado
  for each row execute function public.otc_estado_rev();

-- Cambios en vivo para todos los visitantes
do $$ begin
  alter publication supabase_realtime add table public.otc_estado;
exception when duplicate_object then null; end $$;

-- 3) Agrega aquí los correos de los organizadores.
--    Cada uno necesita además un usuario en Authentication → Users → Add user
--    (con ese mismo correo y una contraseña, marcando "Auto Confirm User").
insert into public.otc_organizadores (email) values
  ('danielitharamirez62@gmail.com')
  -- , ('otro.organizador@correo.com')
on conflict (email) do nothing;
