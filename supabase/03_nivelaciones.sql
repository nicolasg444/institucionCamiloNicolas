-- =====================================================================
--  SUITE ESCOLAR · 03 · Nivelaciones: plan de mejoramiento + sustentación
-- ---------------------------------------------------------------------
--  Qué hace:
--   1. El docente registra la NOTA DEL PLAN presentado (módulo Comisiones).
--   2. Con esa nota el estudiante queda HABILITADO para sustentar: lo ve en
--      el portal de su familia con el enlace a la evaluación.
--   3. La sustentación es una evaluación del constructor tipo Saber. Cuando
--      el estudiante la presenta, su nota llega sola a la nivelación.
--   4. NOTA FINAL = plan × 30% + sustentación × 70% (escala 1.0 a 5.0).
--   5. La planilla de Notas muestra esa nota en la columna "Nivelación" y la
--      usa en la definitiva del año (promedio de los 4 periodos).
--
--  Orden: después de 01 y 02. Supabase → SQL Editor → pegar todo → Run.
--  Es seguro ejecutarlo varias veces. No borra datos.
-- =====================================================================

create extension if not exists pgcrypto;

create table if not exists public.siee_nivelaciones (
  id uuid primary key default gen_random_uuid(),
  colegio_id text not null default 'tomas-carrasquilla-ied',
  anio integer not null,
  curso text not null,
  periodo text not null,                 -- 'PERIODO I' … 'PERIODO IV' (igual que en Notas)
  area text,
  asignatura text not null,
  documento text not null,
  estudiante_nombre text,
  docente_nombre text,
  nota_periodo numeric,                  -- definitiva original del periodo (referencia)
  nota_plan numeric check (nota_plan between 1 and 5),
  fecha_nota_plan timestamptz,
  evaluacion_id uuid,                    -- evaluación de sustentación (constructor tipo Saber)
  codigo_evaluacion text,
  nota_sustentacion numeric check (nota_sustentacion between 1 and 5),
  fecha_sustentacion timestamptz,
  nota_final numeric,                    -- plan 30% + sustentación 70%
  estado text not null default 'Esperando plan',
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create unique index if not exists siee_nivelaciones_uq
  on public.siee_nivelaciones (colegio_id, anio, curso, periodo, asignatura, documento);
create index if not exists siee_nivelaciones_eval_idx
  on public.siee_nivelaciones (evaluacion_id, documento);

-- ---------------------------------------------------------------------
-- Cálculo automático de la nota final y del estado
-- ---------------------------------------------------------------------
create or replace function public.suite_nivelacion_calcular()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if tg_op = 'INSERT' then
    new.fecha_nota_plan := case when new.nota_plan is null then null else now() end;
  elsif new.nota_plan is distinct from old.nota_plan then
    new.fecha_nota_plan := case when new.nota_plan is null then null else now() end;
  end if;
  if new.nota_plan is not null and new.nota_sustentacion is not null then
    new.nota_final := round(new.nota_plan * 0.3 + new.nota_sustentacion * 0.7, 1);
  else
    new.nota_final := null;
  end if;
  new.estado := case
    when new.nota_final is not null then case when new.nota_final >= 3.0 then 'Aprobó' else 'No aprobó' end
    when new.nota_plan is null then 'Esperando plan'
    when new.evaluacion_id is null then 'Habilitado: falta publicar la sustentación'
    else 'Habilitado para sustentar'
  end;
  new.updated_at := now();
  return new;
end $$;

drop trigger if exists suite_nivelacion_calcular on public.siee_nivelaciones;
create trigger suite_nivelacion_calcular before insert or update on public.siee_nivelaciones
  for each row execute function public.suite_nivelacion_calcular();

-- ---------------------------------------------------------------------
-- Cuando el estudiante presenta la sustentación, su nota pasa a la
-- nivelación. Solo cuenta si ya estaba habilitado (con nota del plan) y
-- solo el primer intento; el docente puede reiniciarla desde Comisiones.
-- ---------------------------------------------------------------------
create or replace function public.suite_nivelacion_desde_resultado()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.evaluacion_id is null or new.documento is null or new.nota is null then
    return new;
  end if;
  update public.siee_nivelaciones n
     set nota_sustentacion = least(greatest(new.nota, 1), 5),
         fecha_sustentacion = now()
   where n.evaluacion_id = new.evaluacion_id
     and n.documento = trim(new.documento)
     and n.nota_plan is not null
     and n.nota_sustentacion is null;
  return new;
end $$;

drop trigger if exists suite_nivelacion_desde_resultado on public.resultados_evaluaciones;
create trigger suite_nivelacion_desde_resultado after insert on public.resultados_evaluaciones
  for each row execute function public.suite_nivelacion_desde_resultado();

-- ---------------------------------------------------------------------
-- Antes de empezar una evaluación: ¿es una sustentación? ¿puede presentarla?
--   'no_aplica'     → evaluación normal, sigue sin restricciones
--   'habilitado'    → tiene nota del plan y aún no ha sustentado
--   'sin_plan'      → es sustentación, pero el docente no ha calificado el plan
--   'ya_presento'   → ya sustentó
--   'no_inscrito'   → es sustentación, pero este estudiante no tiene nivelación
-- ---------------------------------------------------------------------
create or replace function public.suite_sustentacion_estado(p_evaluacion uuid, p_documento text)
returns text language sql stable security definer set search_path = public, pg_temp as $$
  select case
    when not exists (select 1 from public.siee_nivelaciones where evaluacion_id = p_evaluacion) then 'no_aplica'
    when exists (select 1 from public.siee_nivelaciones where evaluacion_id = p_evaluacion
                   and documento = trim(p_documento) and nota_sustentacion is not null) then 'ya_presento'
    when exists (select 1 from public.siee_nivelaciones where evaluacion_id = p_evaluacion
                   and documento = trim(p_documento) and nota_plan is not null) then 'habilitado'
    when exists (select 1 from public.siee_nivelaciones where evaluacion_id = p_evaluacion
                   and documento = trim(p_documento)) then 'sin_plan'
    else 'no_inscrito'
  end;
$$;

revoke all on function public.suite_nivelacion_desde_resultado() from public, anon, authenticated;
grant execute on function public.suite_sustentacion_estado(uuid, text) to anon, authenticated;

-- ---------------------------------------------------------------------
-- Seguridad: el personal gestiona; la familia solo ve las de su hijo(a)
-- ---------------------------------------------------------------------
alter table public.siee_nivelaciones enable row level security;
drop policy if exists suite_personal on public.siee_nivelaciones;
drop policy if exists suite_familias_lectura on public.siee_nivelaciones;
create policy suite_personal on public.siee_nivelaciones for all to anon, authenticated
  using ((select public.suite_es_personal())) with check ((select public.suite_es_personal()));
create policy suite_familias_lectura on public.siee_nivelaciones for select to anon, authenticated
  using (documento in (select public.suite_mis_estudiantes()));

notify pgrst, 'reload schema';
