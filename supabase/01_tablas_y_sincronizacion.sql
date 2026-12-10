-- =====================================================================
--  SUITE ESCOLAR 2026 · Colegio Tomás Carrasquilla I.E.D.
--  01 · Tablas faltantes, alineación de columnas y sincronización
-- ---------------------------------------------------------------------
--  Cómo usarlo: Supabase → SQL Editor → New query → pegar todo → Run.
--  Es seguro ejecutarlo varias veces (idempotente). No borra datos.
-- =====================================================================

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------
-- 1. TABLAS QUE USAN LOS MÓDULOS Y NO EXISTÍAN
-- ---------------------------------------------------------------------

-- Caracterización socioeducativa (formulario de familias / estudiantes)
create table if not exists public.caracterizacion_estudiantes (
  id               uuid primary key default gen_random_uuid(),
  colegio_id       text not null default 'tomas-carrasquilla-ied',
  anio             integer default extract(year from now())::int,
  documento        text,
  nombre           text,
  curso            text,
  edad             integer,
  barrio           text,
  eps              text,
  diagnostico      text,
  obs_salud        text,
  desayuno         text,
  desplazamiento   text,
  internet         text,
  dispositivo      text,
  tiempo_estudio   text,
  acompanamiento   text,
  apoyo_tecnico    text,
  area_fuerte      text,
  area_debil       text,
  interes          text,
  repitencia       text,
  convivencia      text,
  bullying         text,
  socializacion    text,
  manejo_emocional text,
  estilos_aprendizaje text,
  diligenciado_por text,
  rol_diligencia   text,
  created_at       timestamptz not null default now()
);
create index if not exists caracterizacion_colegio_doc_idx
  on public.caracterizacion_estudiantes (colegio_id, documento);

-- Excusas de inasistencia (antes quedaban solo en el navegador de quien las registraba)
create table if not exists public.sigae_excusas (
  id                   uuid primary key default gen_random_uuid(),
  colegio_id           text not null default 'tomas-carrasquilla-ied',
  documento_estudiante text not null,
  fecha                date not null,
  motivo               text,
  observacion          text,
  estado               text not null default 'PENDIENTE',
  registrado_por       text,
  resuelto_por         text,
  created_at           timestamptz not null default now()
);
create index if not exists sigae_excusas_colegio_idx on public.sigae_excusas (colegio_id, fecha);

-- Horario institucional publicado (un documento JSON por colegio)
create table if not exists public.horarios_estado (
  colegio_id      text primary key,
  estado          jsonb not null default '{}'::jsonb,
  actualizado_por text,
  updated_at      timestamptz not null default now()
);

-- Consolidados de notas cargados en Analítica académica
create table if not exists public.analitica_consolidados (
  id             uuid primary key default gen_random_uuid(),
  colegio_id     text not null default 'tomas-carrasquilla-ied',
  anio           integer,
  nombre_archivo text,
  cursos         jsonb,
  datos          jsonb not null,
  cargado_por    text,
  created_at     timestamptz not null default now()
);
create index if not exists analitica_colegio_idx on public.analitica_consolidados (colegio_id, created_at desc);

-- Observador del estudiante: ficha ampliada y docentes
create table if not exists public.obs_estudiantes (
  id               text primary key,
  colegio_id       text not null default 'tomas-carrasquilla-ied',
  sede             text,
  grado_cod        text,
  grupo            text,
  doc              text,
  apellido1        text,
  apellido2        text,
  nombre1          text,
  nombre2          text,
  nombre_completo  text,
  genero           text,
  fecha_nacimiento text,
  edad             integer,
  discapacidad     text,
  eps              text,
  acudiente1       text,
  acudiente2       text,
  telefonos        text,
  barrio           text,
  correo           text,
  updated_at       timestamptz not null default now()
);
create index if not exists obs_estudiantes_doc_idx on public.obs_estudiantes (doc);

create table if not exists public.obs_docentes (
  id                text primary key,
  colegio_id        text not null default 'tomas-carrasquilla-ied',
  nombre            text not null,
  documento         text,
  area              text,
  correo            text,
  telefono          text,
  sede              text,
  rol_institucional text,
  updated_at        timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- 2. COLUMNAS QUE EL CÓDIGO USA Y LA BASE NO TENÍA
--    (las columnas antiguas se conservan y se mantienen sincronizadas)
-- ---------------------------------------------------------------------

-- Directorio de estudiantes: columnas compartidas por todos los módulos
alter table public.core_estudiantes
  add column if not exists nombre_completo    text,
  add column if not exists apellidos          text,
  add column if not exists nombres            text,
  add column if not exists grado              text,
  add column if not exists jornada            text,
  add column if not exists acudiente_nombre   text,
  add column if not exists acudiente_tel      text,
  add column if not exists acudiente_telefono text,
  add column if not exists acudiente_correo   text,
  add column if not exists tiene_piar         boolean default false,
  add column if not exists estado             text default 'Activo',
  add column if not exists estado_matricula   text default 'Activo',
  add column if not exists anio_lectivo       integer,
  add column if not exists updated_at         timestamptz default now(),
  add column if not exists verificado         boolean not null default true,
  add column if not exists registrado_por     text;

-- Carga académica: quién registró cada materia (coordinación o el propio docente)
alter table public.notas_carga_academica
  add column if not exists origen         text not null default 'coordinacion',
  add column if not exists registrada_por text;

-- Observador: registros (anotaciones, descargos, compromisos, firmas)
alter table public.obs_registros
  add column if not exists student_id             text,
  add column if not exists hora                   text,
  add column if not exists tipo                   text,
  add column if not exists docente                text,
  add column if not exists hechos                 text,
  add column if not exists firma_est_img          text,
  add column if not exists nombre_acudiente_firma text,
  add column if not exists firma_acu_img          text,
  add column if not exists firma_docente_img      text,
  add column if not exists estado_compromiso      text,
  add column if not exists bitacora               jsonb default '[]'::jsonb;
create index if not exists obs_registros_student_idx on public.obs_registros (student_id);

-- Directores de grupo (el código usa grupo/docente_nombre; la tabla tenía curso/director_nombre)
alter table public.obs_directores_grupo
  add column if not exists grupo          text,
  add column if not exists docente_nombre text,
  add column if not exists director_nombre text;

-- Cartera: estudiantes
alter table public.cartera_estudiantes
  add column if not exists id                  uuid default gen_random_uuid(),
  add column if not exists nombre_estudiante   text,
  add column if not exists documento_acudiente text,
  add column if not exists nombre_acudiente    text,
  add column if not exists email_acudiente     text,
  add column if not exists telefono_acudiente  text,
  add column if not exists valor_pension_base  numeric;
update public.cartera_estudiantes set id = gen_random_uuid() where id is null;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'cartera_estudiantes_id_key') then
    alter table public.cartera_estudiantes add constraint cartera_estudiantes_id_key unique (id);
  end if;
end $$;

-- Cartera: facturas
alter table public.cartera_facturas
  add column if not exists referencia        text,
  add column if not exists periodo           text,
  add column if not exists estado            text default 'PENDIENTE',
  add column if not exists metodo_pago       text,
  add column if not exists fecha_pago        text,
  add column if not exists estudiante_id     uuid,
  add column if not exists concepto          text,
  add column if not exists valor_cop         numeric,
  add column if not exists fecha_vencimiento date;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'cartera_facturas_estudiante_fk') then
    alter table public.cartera_facturas add constraint cartera_facturas_estudiante_fk
      foreign key (estudiante_id) references public.cartera_estudiantes (id) on delete cascade;
  end if;
end $$;
-- Si el id de facturas es texto sin valor por defecto, se genera automáticamente
do $$ begin
  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'cartera_facturas'
               and column_name = 'id' and data_type = 'text' and column_default is null) then
    alter table public.cartera_facturas alter column id set default gen_random_uuid()::text;
  end if;
end $$;

-- En estas tablas las columnas antiguas dejan de ser obligatorias (el código ya no las envía;
-- los disparadores de la sección 4 las rellenan).
do $$
declare r record;
begin
  for r in
    select c.table_name, c.column_name
    from information_schema.columns c
    where c.table_schema = 'public'
      and c.table_name in ('cartera_estudiantes', 'cartera_facturas', 'obs_registros', 'obs_directores_grupo')
      and c.is_nullable = 'NO'
      and c.column_name not in (
        select a.attname from pg_index i
        join pg_attribute a on a.attrelid = i.indrelid and a.attnum = any (i.indkey)
        where i.indrelid = format('public.%I', c.table_name)::regclass and i.indisprimary)
  loop
    execute format('alter table public.%I alter column %I drop not null', r.table_name, r.column_name);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 3. INSTITUCIÓN POR DEFECTO Y RESTRICCIONES ÚNICAS (necesarias para "guardar/actualizar")
-- ---------------------------------------------------------------------

-- Todas las tablas con colegio_id quedan con la institución por defecto
do $$
declare r record;
begin
  for r in
    select table_name from information_schema.columns
    where table_schema = 'public' and column_name = 'colegio_id'
  loop
    execute format('alter table public.%I alter column colegio_id set default %L',
                   r.table_name, 'tomas-carrasquilla-ied');
  end loop;
end $$;
update public.cartera_estudiantes  set colegio_id = 'tomas-carrasquilla-ied' where colegio_id is null;
update public.cartera_facturas     set colegio_id = 'tomas-carrasquilla-ied' where colegio_id is null;
update public.obs_directores_grupo set colegio_id = 'tomas-carrasquilla-ied' where colegio_id is null;
update public.obs_registros        set colegio_id = 'tomas-carrasquilla-ied' where colegio_id is null;

-- Crea un índice único; si hay duplicados avisa y continúa en lugar de fallar
create or replace function pg_temp.suite_unico(p_nombre text, p_tabla text, p_columnas text)
returns void language plpgsql as $$
begin
  execute format('create unique index if not exists %I on public.%I (%s)', p_nombre, p_tabla, p_columnas);
exception when unique_violation then
  raise notice 'No se creó % porque % tiene registros duplicados en (%). Depúrelos y vuelva a ejecutar.',
    p_nombre, p_tabla, p_columnas;
end $$;

select pg_temp.suite_unico('core_estudiantes_colegio_doc_uq',      'core_estudiantes',          'colegio_id, documento');
select pg_temp.suite_unico('alerta_riesgo_colegio_doc_uq',         'alerta_estudiantes_riesgo', 'colegio_id, documento');
select pg_temp.suite_unico('actas_colegio_numero_uq',              'actas_institucionales',     'colegio_id, numero_acta');
select pg_temp.suite_unico('cartera_estudiantes_codigo_uq',        'cartera_estudiantes',       'codigo_estudiante');
select pg_temp.suite_unico('siee_planes_uq',                       'siee_planes_mejoramiento',  'colegio_id, curso, periodo, documento');
select pg_temp.suite_unico('siee_comisiones_uq',                   'siee_comisiones',           'colegio_id, curso, periodo');
select pg_temp.suite_unico('curriculo_macro_uq',                   'curriculo_macro_malla',     'colegio_id, anio, nombre_area, nivel_educativo');
select pg_temp.suite_unico('curriculo_plan_area_uq',               'curriculo_plan_area',       'colegio_id, anio, asignatura, grado, periodo');
select pg_temp.suite_unico('notas_carga_uq',                       'notas_carga_academica',     'colegio_id, anio, curso, asignatura');
select pg_temp.suite_unico('notas_calificaciones_uq',              'notas_calificaciones',      'colegio_id, anio, curso, periodo, asignatura, documento_estudiante');
select pg_temp.suite_unico('sigae_asistencia_uq',                  'sigae_asistencia',          'colegio_id, fecha, curso, asignatura, bloque, documento_estudiante');
select pg_temp.suite_unico('obs_directores_colegio_grupo_uq',      'obs_directores_grupo',      'colegio_id, grupo');
select pg_temp.suite_unico('ley1620_casos_codigo_uq',              'ley1620_casos',             'colegio_id, codigo_caso');
select pg_temp.suite_unico('ley1620_actas_numero_uq',              'ley1620_actas_comite',      'colegio_id, numero_acta');

-- ---------------------------------------------------------------------
-- 4. SINCRONIZACIÓN AUTOMÁTICA ENTRE COLUMNAS Y MÓDULOS
-- ---------------------------------------------------------------------

-- 4.1 Directorio de estudiantes: un solo dato, todos los nombres de columna coherentes
create or replace function public.suite_sync_core_estudiante()
returns trigger language plpgsql as $$
begin
  new.documento := nullif(trim(new.documento), '');
  new.curso     := nullif(trim(new.curso), '');
  new.nombre_completo := coalesce(nullif(trim(new.nombre_completo), ''),
                                  upper(trim(concat_ws(' ', new.apellidos, new.nombres))));
  if new.curso ~ '^\d{3,4}$' and coalesce(new.grado, '') = '' then
    new.grado := regexp_replace(ltrim(new.curso, '0'), '\d{2}$', '');
  end if;
  new.acudiente_tel      := coalesce(nullif(new.acudiente_tel, ''), new.acudiente_telefono);
  new.acudiente_telefono := coalesce(nullif(new.acudiente_telefono, ''), new.acudiente_tel);
  if tg_op = 'UPDATE' and new.estado is distinct from old.estado then
    new.estado_matricula := new.estado;
  elsif tg_op = 'UPDATE' and new.estado_matricula is distinct from old.estado_matricula then
    new.estado := new.estado_matricula;
  else
    new.estado           := coalesce(new.estado, new.estado_matricula, 'Activo');
    new.estado_matricula := coalesce(new.estado_matricula, new.estado);
  end if;
  new.anio_lectivo := coalesce(new.anio_lectivo, extract(year from now())::int);
  new.updated_at   := now();
  return new;
end $$;
drop trigger if exists suite_sync_core_estudiante on public.core_estudiantes;
create trigger suite_sync_core_estudiante before insert or update on public.core_estudiantes
  for each row execute function public.suite_sync_core_estudiante();

-- Completa los registros que ya existían
update public.core_estudiantes set updated_at = now();

-- 4.2 Si el directorio cambia nombre o curso, cartera lo refleja
create or replace function public.suite_propagar_estudiante()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.nombre_completo is distinct from old.nombre_completo or new.curso is distinct from old.curso then
    update public.cartera_estudiantes
       set nombre_estudiante = new.nombre_completo, curso = new.curso
     where upper(codigo_estudiante) = upper(new.documento);
  end if;
  return null;
end $$;
drop trigger if exists suite_propagar_estudiante on public.core_estudiantes;
create trigger suite_propagar_estudiante after update on public.core_estudiantes
  for each row execute function public.suite_propagar_estudiante();

-- 4.3 Directores de grupo: grupo <-> curso, docente_nombre <-> director_nombre
create or replace function public.suite_sync_director()
returns trigger language plpgsql as $$
begin
  if tg_op = 'UPDATE' and new.docente_nombre is distinct from old.docente_nombre then
    new.director_nombre := new.docente_nombre;
  elsif tg_op = 'UPDATE' and new.director_nombre is distinct from old.director_nombre then
    new.docente_nombre := new.director_nombre;
  end if;
  new.grupo           := coalesce(new.grupo, new.curso);
  new.curso           := coalesce(new.curso, new.grupo);
  new.docente_nombre  := coalesce(new.docente_nombre, new.director_nombre);
  new.director_nombre := coalesce(new.director_nombre, new.docente_nombre);
  return new;
end $$;
drop trigger if exists suite_sync_director on public.obs_directores_grupo;
create trigger suite_sync_director before insert or update on public.obs_directores_grupo
  for each row execute function public.suite_sync_director();

-- 4.4 Cartera: columnas nuevas <-> antiguas
create or replace function public.suite_sync_cartera_estudiante()
returns trigger language plpgsql as $$
begin
  new.nombre_estudiante   := coalesce(new.nombre_estudiante, new.estudiante);
  new.estudiante          := coalesce(new.nombre_estudiante, new.estudiante);
  new.nombre_acudiente    := coalesce(new.nombre_acudiente, new.acudiente);
  new.acudiente           := coalesce(new.nombre_acudiente, new.acudiente);
  new.documento_acudiente := coalesce(new.documento_acudiente, new.cedula);
  new.cedula              := coalesce(new.documento_acudiente, new.cedula);
  new.email_acudiente     := coalesce(new.email_acudiente, new.correo);
  new.correo              := coalesce(new.email_acudiente, new.correo);
  new.valor_pension_base  := coalesce(new.valor_pension_base, new.pension);
  new.pension             := coalesce(new.valor_pension_base, new.pension);
  new.colegio_id          := coalesce(new.colegio_id, 'tomas-carrasquilla-ied');
  return new;
end $$;
drop trigger if exists suite_sync_cartera_estudiante on public.cartera_estudiantes;
create trigger suite_sync_cartera_estudiante before insert or update on public.cartera_estudiantes
  for each row execute function public.suite_sync_cartera_estudiante();

create or replace function public.suite_sync_cartera_factura()
returns trigger language plpgsql as $$
declare e public.cartera_estudiantes%rowtype;
begin
  new.valor_cop := coalesce(new.valor_cop, new.valor);
  new.valor     := coalesce(new.valor_cop, new.valor);
  if new.estudiante_id is not null then
    select * into e from public.cartera_estudiantes where id = new.estudiante_id;
    if found then
      new.codigo_estudiante := coalesce(new.codigo_estudiante, e.codigo_estudiante);
      new.estudiante        := coalesce(new.estudiante, e.nombre_estudiante);
      new.curso             := coalesce(new.curso, e.curso);
      new.acudiente         := coalesce(new.acudiente, e.nombre_acudiente);
      new.cedula            := coalesce(new.cedula, e.documento_acudiente);
      new.colegio_id        := coalesce(new.colegio_id, e.colegio_id);
    end if;
  end if;
  new.colegio_id := coalesce(new.colegio_id, 'tomas-carrasquilla-ied');
  return new;
end $$;
drop trigger if exists suite_sync_cartera_factura on public.cartera_facturas;
create trigger suite_sync_cartera_factura before insert or update on public.cartera_facturas
  for each row execute function public.suite_sync_cartera_factura();

-- 4.5 Observador: el curso y el estado del registro se completan solos
create or replace function public.suite_sync_obs_registro()
returns trigger language plpgsql as $$
begin
  if new.curso is null and new.student_id is not null then
    select grupo into new.curso from public.obs_estudiantes where id = new.student_id;
  end if;
  new.estado_compromiso := coalesce(new.estado_compromiso, new.estado);
  new.estado            := coalesce(new.estado_compromiso, new.estado);
  new.colegio_id        := coalesce(new.colegio_id, 'tomas-carrasquilla-ied');
  return new;
end $$;
drop trigger if exists suite_sync_obs_registro on public.obs_registros;
create trigger suite_sync_obs_registro before insert or update on public.obs_registros
  for each row execute function public.suite_sync_obs_registro();

-- 4.6 Al abrir un PIAR, el directorio marca al estudiante con PIAR
create or replace function public.suite_marcar_piar()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  update public.core_estudiantes set tiene_piar = true
   where documento = new.documento
     and coalesce(colegio_id, 'tomas-carrasquilla-ied') = coalesce(new.colegio_id, 'tomas-carrasquilla-ied')
     and tiene_piar is distinct from true;
  return null;
end $$;
drop trigger if exists suite_marcar_piar on public.piar_estudiantes;
create trigger suite_marcar_piar after insert on public.piar_estudiantes
  for each row execute function public.suite_marcar_piar();

-- ---------------------------------------------------------------------
-- 5. CONSULTA SEGURA PARA EL INGRESO DE FAMILIAS
--    Devuelve solo los datos básicos de un estudiante (no toda la tabla).
-- ---------------------------------------------------------------------
create or replace function public.suite_estudiante_familia(p_colegio text, p_documento text)
returns setof jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
           'id', e.id, 'documento', e.documento, 'tipo_doc', e.tipo_doc,
           'apellidos', e.apellidos, 'nombres', e.nombres, 'nombre_completo', e.nombre_completo,
           'curso', e.curso, 'grado', e.grado, 'jornada', e.jornada,
           'acudiente_nombre', e.acudiente_nombre, 'tiene_piar', e.tiene_piar,
           'estado', coalesce(e.estado, e.estado_matricula))
    from public.core_estudiantes e
   where e.colegio_id = p_colegio
     and e.documento = trim(p_documento)
     and coalesce(e.estado, e.estado_matricula, 'Activo') <> 'Retirado'
   limit 1;
$$;
grant execute on function public.suite_estudiante_familia(text, text) to anon, authenticated;

-- ---------------------------------------------------------------------
-- 6. ACTUALIZACIÓN EN TIEMPO REAL (mensajes, comunicados y observador)
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['comunicados', 'mensajes_padres', 'obs_registros', 'obs_estudiantes', 'cronograma_actividades']
    loop
      if not exists (select 1 from pg_publication_tables
                     where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 7. PERMISOS EXPLÍCITOS PARA LA API
--    Desde 2026 Supabase puede crear tablas nuevas sin exponerlas a la API.
--    Sin estas líneas los módulos no podrían leer ni guardar en ellas.
--    (No reemplaza la seguridad por filas: ver 02_seguridad_rls.sql)
-- ---------------------------------------------------------------------
grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on
  public.caracterizacion_estudiantes, public.sigae_excusas, public.horarios_estado,
  public.analitica_consolidados, public.obs_estudiantes, public.obs_docentes
  to anon, authenticated;

-- Recarga el esquema de la API para que vea las tablas y relaciones nuevas
notify pgrst, 'reload schema';
