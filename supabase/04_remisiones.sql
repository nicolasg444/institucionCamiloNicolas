-- =====================================================================
--  SUITE ESCOLAR · 04 · Remisiones a Orientación
-- ---------------------------------------------------------------------
--  Qué hace:
--   1. Desde Alertas tempranas (o desde el mismo módulo) se remite un
--      estudiante a Orientación con el motivo, la prioridad y quién remite.
--   2. Orientación la recibe en el módulo "Remisiones a Orientación",
--      registra su seguimiento y la cierra.
--   3. Es información confidencial: SOLO la ven rectoría/coordinación
--      (perfil directivo) y orientación. Ni docentes ni familias.
--
--  Orden: después de 01 y 02. Supabase → SQL Editor → pegar todo → Run.
--  Es seguro ejecutarlo varias veces. No borra datos.
--  Si vuelve a ejecutar 02_cuentas_y_seguridad.sql, ejecute de nuevo este.
-- =====================================================================

create extension if not exists pgcrypto;

create table if not exists public.orientacion_remisiones (
  id uuid primary key default gen_random_uuid(),
  colegio_id text not null default 'tomas-carrasquilla-ied',
  documento text not null,
  estudiante_nombre text,
  curso text,
  origen text default 'Alertas tempranas',
  nivel_riesgo text,
  indice_riesgo numeric,
  motivo text not null,
  descripcion text,
  prioridad text not null default 'Normal',        -- Normal · Alta · Urgente
  remitido_por text,
  cargo_remitente text,
  estado text not null default 'Nueva',            -- Nueva · En atención · Cerrada
  atendida_por text,
  seguimiento jsonb not null default '[]'::jsonb,  -- [{ fecha, autor, texto, estado }]
  fecha_cierre timestamptz,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create index if not exists orientacion_remisiones_estado_idx on public.orientacion_remisiones (colegio_id, estado);
create index if not exists orientacion_remisiones_doc_idx on public.orientacion_remisiones (colegio_id, documento);

-- Fecha de actualización y de cierre automáticas
create or replace function public.suite_remision_fechas()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  new.updated_at := now();
  if new.estado = 'Cerrada' and new.fecha_cierre is null then new.fecha_cierre := now(); end if;
  if new.estado <> 'Cerrada' then new.fecha_cierre := null; end if;
  return new;
end $$;

drop trigger if exists suite_remision_fechas on public.orientacion_remisiones;
create trigger suite_remision_fechas before insert or update on public.orientacion_remisiones
  for each row execute function public.suite_remision_fechas();

-- ---------------------------------------------------------------------
-- Seguridad: solo directivos y orientación (información confidencial)
-- ---------------------------------------------------------------------
alter table public.orientacion_remisiones enable row level security;
drop policy if exists suite_personal on public.orientacion_remisiones;
drop policy if exists suite_familias_lectura on public.orientacion_remisiones;
drop policy if exists suite_orientacion on public.orientacion_remisiones;
create policy suite_orientacion on public.orientacion_remisiones for all to anon, authenticated
  using ((select public.suite_rol()) in ('directivo', 'orientacion'))
  with check ((select public.suite_rol()) in ('directivo', 'orientacion'));

grant select, insert, update, delete on public.orientacion_remisiones to anon, authenticated;

notify pgrst, 'reload schema';
