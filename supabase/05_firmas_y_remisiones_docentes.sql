-- ============================================================================
--  SUITE ESCOLAR · 05 · Firmas del acta de comisión + remisiones desde docentes
-- ----------------------------------------------------------------------------
--  Qué hace:
--   1. Guarda las firmas (dibujadas o electrónicas con la cuenta) del acta de
--      la Comisión de Evaluación (columna firmas en siee_comisiones).
--   2. Permite que cualquier persona del colegio (docentes, directores de
--      grupo) ENVÍE una remisión a Orientación. Leerlas, atenderlas y
--      cerrarlas sigue siendo solo de orientación y directivos.
--
--  Orden: después de 04. Supabase → SQL Editor → pegar todo → Run.
--  Es seguro ejecutarlo varias veces. No borra datos.
-- ============================================================================

alter table public.siee_comisiones
  add column if not exists firmas jsonb not null default '[]'::jsonb;

-- Enviar remisiones: todo el personal; ver/editar: solo directivos y orientación
drop policy if exists suite_personal_remite on public.orientacion_remisiones;
create policy suite_personal_remite on public.orientacion_remisiones for insert to anon, authenticated
  with check ((select public.suite_es_personal()));

notify pgrst, 'reload schema';
