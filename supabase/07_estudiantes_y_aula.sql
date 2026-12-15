-- ============================================================================
--  SUITE ESCOLAR · 07 · Cuentas de estudiantes + Aula virtual (tipo Canvas)
-- ----------------------------------------------------------------------------
--  Qué hace:
--   1. CUENTAS DE ESTUDIANTE: cada estudiante entra con SU documento y SU
--      contraseña (distinta a la de su familia). El colegio las asigna desde
--      "Usuarios y accesos" (una por una o todo el curso de una vez).
--      El estudiante NO puede escribir a los docentes ni ver los mensajes de
--      su familia, ni firmar por su acudiente.
--   2. AULA VIRTUAL: los docentes publican tareas, materiales y anuncios por
--      curso y asignatura; el estudiante entrega (texto y enlace) y el docente
--      califica con comentario. Avisos automáticos por la campanita.
--
--  Orden: después de 06. Supabase → SQL Editor → pegar todo → Run.
--  Es seguro ejecutarlo varias veces. No borra datos.
-- ============================================================================

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------------
-- 1. Nuevo tipo de cuenta: estudiante
-- ---------------------------------------------------------------------------
do $$
declare c record;
begin
  for c in select conname from pg_constraint
            where conrelid = 'public.suite_usuarios'::regclass and contype = 'c'
              and (pg_get_constraintdef(oid) ilike '%tipo%' or pg_get_constraintdef(oid) ilike '%rol%') loop
    execute format('alter table public.suite_usuarios drop constraint %I', c.conname);
  end loop;
  for c in select conname from pg_constraint
            where conrelid = 'public.suite_notificaciones'::regclass and contype = 'c'
              and pg_get_constraintdef(oid) ilike '%para_tipo%' loop
    execute format('alter table public.suite_notificaciones drop constraint %I', c.conname);
  end loop;
end $$;
alter table public.suite_usuarios add constraint suite_usuarios_tipo_check check (tipo in ('personal', 'familia', 'estudiante'));
alter table public.suite_usuarios add constraint suite_usuarios_rol_check check (rol in ('directivo', 'orientacion', 'docente', 'acudiente', 'estudiante'));
alter table public.suite_notificaciones add constraint suite_notificaciones_para_tipo_check check (para_tipo in ('personal', 'familia', 'estudiante', 'rol'));

-- Cursos de los estudiantes de la cuenta (el propio, si es un estudiante)
create or replace function public.suite_mis_cursos()
returns setof text language sql stable security definer set search_path = public, pg_temp as $$
  select distinct e.curso from public.core_estudiantes e
   where e.documento in (select public.suite_mis_estudiantes())
     and e.colegio_id = (select colegio_id from public.suite_usuarios where id = public.suite_usuario_id());
$$;

-- Ingreso del estudiante: su documento + su contraseña
create or replace function public.suite_login_estudiante(p_colegio text, p_documento text, p_clave text)
returns jsonb language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare u public.suite_usuarios%rowtype; v_doc text := trim(coalesce(p_documento, '')); v_estado text;
begin
  select * into u from public.suite_usuarios where colegio_id = p_colegio and tipo = 'estudiante' and documento = v_doc;
  if not found then
    return jsonb_build_object('error', 'Documento o contraseña incorrectos. Si aún no tiene contraseña, pídala a su director(a) de grupo.');
  end if;
  if not u.activo then return jsonb_build_object('error', 'Esta cuenta está desactivada. Comuníquese con el colegio.'); end if;
  if u.bloqueado_hasta is not null and u.bloqueado_hasta > now() then
    return jsonb_build_object('error', 'Demasiados intentos fallidos. Espere 15 minutos.');
  end if;
  select coalesce(estado, estado_matricula, 'Activo') into v_estado from public.core_estudiantes where colegio_id = p_colegio and documento = v_doc;
  if coalesce(v_estado, 'Retirado') <> 'Activo' then
    return jsonb_build_object('error', 'Su matrícula no está activa. Comuníquese con secretaría.');
  end if;
  if u.clave_hash is null or u.clave_hash <> crypt(coalesce(p_clave, ''), u.clave_hash) then
    update public.suite_usuarios set intentos = intentos + 1,
           bloqueado_hasta = case when intentos + 1 >= 5 then now() + interval '15 minutes' end
     where id = u.id;
    return jsonb_build_object('error', 'Documento o contraseña incorrectos.');
  end if;
  return public.suite_abrir_sesion(u.id) || jsonb_build_object('estudiante_actual', v_doc);
end $$;

-- Crea o cambia la contraseña de un estudiante (cualquier persona del colegio)
create or replace function public.suite_staff_acceso_alumno(p_documento text, p_clave text)
returns jsonb language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare yo public.suite_usuarios%rowtype; acc public.suite_usuarios%rowtype; e record; v_doc text := trim(coalesce(p_documento, ''));
begin
  select * into yo from public.suite_usuarios where id = public.suite_usuario_id();
  if not found or yo.tipo <> 'personal' then raise exception 'Solo el personal del colegio.'; end if;
  perform public.suite_validar_clave(p_clave);
  select coalesce(nombre_completo, trim(concat_ws(' ', apellidos, nombres))) as nombre, curso,
         coalesce(estado, estado_matricula, 'Activo') as estado
    into e from public.core_estudiantes where colegio_id = yo.colegio_id and documento = v_doc;
  if not found then raise exception 'No existe un estudiante con ese documento.'; end if;
  if e.estado <> 'Activo' then raise exception 'La matrícula de este estudiante no está activa.'; end if;
  select * into acc from public.suite_usuarios where colegio_id = yo.colegio_id and tipo = 'estudiante' and documento = v_doc;
  if found then
    update public.suite_usuarios set clave_hash = crypt(p_clave, gen_salt('bf', 10)), activo = true, intentos = 0,
           bloqueado_hasta = null, nombre = e.nombre where id = acc.id;
    delete from public.suite_sesiones where usuario_id = acc.id;
  else
    insert into public.suite_usuarios (colegio_id, tipo, rol, cargo, documento, nombre, clave_hash, creado_por)
    values (yo.colegio_id, 'estudiante', 'estudiante', 'Estudiante', v_doc, e.nombre, crypt(p_clave, gen_salt('bf', 10)), yo.nombre)
    returning * into acc;
  end if;
  insert into public.suite_familia_estudiantes (usuario_id, colegio_id, documento_estudiante)
  values (acc.id, yo.colegio_id, v_doc) on conflict do nothing;
  return jsonb_build_object('documento', v_doc, 'nombre', e.nombre, 'curso', e.curso);
end $$;

-- Contraseñas para todo un curso (solo a quienes no tienen; p_todos = también cambia las existentes)
create or replace function public.suite_staff_claves_curso(p_curso text, p_todos boolean default false)
returns jsonb language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare yo public.suite_usuarios%rowtype; r record; v_clave text; b bytea; salida jsonb := '[]'::jsonb;
begin
  select * into yo from public.suite_usuarios where id = public.suite_usuario_id();
  if not found or yo.tipo <> 'personal' then raise exception 'Solo el personal del colegio.'; end if;
  for r in select e.documento, coalesce(e.nombre_completo, trim(concat_ws(' ', e.apellidos, e.nombres))) as nombre, e.curso,
                  (select a.id from public.suite_usuarios a where a.colegio_id = e.colegio_id and a.tipo = 'estudiante' and a.documento = e.documento and a.clave_hash is not null) as cuenta
             from public.core_estudiantes e
            where e.colegio_id = yo.colegio_id and e.curso = trim(p_curso) and coalesce(e.estado, e.estado_matricula, 'Activo') = 'Activo'
            order by 2 loop
    continue when r.cuenta is not null and not coalesce(p_todos, false);
    b := gen_random_bytes(6);
    v_clave := '';
    for i in 0..5 loop v_clave := v_clave || (get_byte(b, i) % 10)::text; end loop;
    perform public.suite_staff_acceso_alumno(r.documento, v_clave);
    salida := salida || jsonb_build_object('documento', r.documento, 'nombre', r.nombre, 'curso', r.curso, 'clave', v_clave);
  end loop;
  return salida;
end $$;

-- Qué estudiantes ya tienen cuenta propia
create or replace function public.suite_staff_accesos_alumnos()
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare yo public.suite_usuarios%rowtype;
begin
  select * into yo from public.suite_usuarios where id = public.suite_usuario_id();
  if not found or yo.tipo <> 'personal' then raise exception 'Solo el personal del colegio.'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('documento', a.documento, 'activo', a.activo, 'ultimo_ingreso', a.ultimo_ingreso))
                     from public.suite_usuarios a
                    where a.colegio_id = yo.colegio_id and a.tipo = 'estudiante' and a.clave_hash is not null), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------------------
-- 2. Qué puede ver y hacer el estudiante (además de lo suyo: notas, asistencia…)
-- ---------------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array['cronograma_actividades', 'comunicados', 'notas_carga_academica', 'curriculo_plan_area', 'obs_directores_grupo'] loop
    if to_regclass('public.' || t) is not null then
      execute format('drop policy if exists suite_familias_lectura on public.%I', t);
      execute format('create policy suite_familias_lectura on public.%I for select to anon, authenticated using ((select public.suite_rol()) in (''acudiente'', ''estudiante''))', t);
    end if;
  end loop;
end $$;
-- Mensajes con los docentes, PIAR y cartera: solo el acudiente
drop policy if exists suite_familias_lectura on public.mensajes_padres;
create policy suite_familias_lectura on public.mensajes_padres for select to anon, authenticated
  using (codigo_estudiante in (select public.suite_mis_estudiantes()) and (select public.suite_rol()) = 'acudiente');
drop policy if exists suite_familias_escritura on public.mensajes_padres;
create policy suite_familias_escritura on public.mensajes_padres for insert to anon, authenticated
  with check (codigo_estudiante in (select public.suite_mis_estudiantes()) and (select public.suite_rol()) = 'acudiente');
drop policy if exists suite_familias_escritura on public.piar_actas;
create policy suite_familias_escritura on public.piar_actas for all to anon, authenticated
  using ((select public.suite_rol()) = 'acudiente' and estudiante_id::text in (select p.id::text from public.piar_estudiantes p where p.documento in (select public.suite_mis_estudiantes())))
  with check ((select public.suite_rol()) = 'acudiente' and estudiante_id::text in (select p.id::text from public.piar_estudiantes p where p.documento in (select public.suite_mis_estudiantes())));
do $$
declare t text;
begin
  foreach t in array array['cartera_estudiantes', 'cartera_facturas'] loop
    if to_regclass('public.' || t) is not null then
      execute format('drop policy if exists suite_familias_lectura on public.%I', t);
      execute format('create policy suite_familias_lectura on public.%I for select to anon, authenticated using (codigo_estudiante in (select public.suite_mis_estudiantes()) and (select public.suite_rol()) = ''acudiente'')', t);
    end if;
  end loop;
end $$;

-- Notificaciones: el estudiante recibe las de su familia (comunicados) y las suyas (tareas)
create or replace function public.suite_notif_es_mia(n public.suite_notificaciones, u public.suite_usuarios)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select n.colegio_id = u.colegio_id and (
    (u.tipo = 'personal' and ((n.para_tipo = 'personal' and n.para = u.documento) or (n.para_tipo = 'rol' and n.para = u.rol))) or
    (u.tipo = 'familia' and n.para_tipo = 'familia' and n.para in (select f.documento_estudiante from public.suite_familia_estudiantes f where f.usuario_id = u.id)) or
    (u.tipo = 'estudiante' and n.para = u.documento and
      (n.para_tipo = 'estudiante' or (n.para_tipo = 'familia' and n.categoria <> 'firma'))));
$$;

-- Firmas de actas: el espacio "estudiante" lo firma el estudiante; el "familia", su acudiente
create or replace function public.suite_firma_pendiente(f jsonb)
returns boolean language sql immutable as $$
  select coalesce(f ->> 'para', '') <> '' and f ->> 'para_tipo' in ('personal', 'familia', 'estudiante')
     and coalesce(f ->> 'firma_b64', '') = '' and coalesce(jsonb_typeof(f -> 'firma'), 'null') = 'null';
$$;

create or replace function public.suite_firma_es_mia(f jsonb, u public.suite_usuarios)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select (u.tipo = 'personal' and f ->> 'para_tipo' = 'personal' and f ->> 'para' = u.documento)
      or (u.tipo = 'estudiante' and f ->> 'para_tipo' = 'estudiante' and f ->> 'para' = u.documento)
      or (u.tipo = 'familia' and f ->> 'para_tipo' = 'familia'
          and f ->> 'para' in (select x.documento_estudiante from public.suite_familia_estudiantes x where x.usuario_id = u.id));
$$;

create or replace function public.suite_acta_para_firmar(p_acta uuid)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare u public.suite_usuarios%rowtype; a public.actas_institucionales%rowtype; f jsonb; i integer := 0;
        lista jsonb := '[]'::jsonb; mio boolean; alguno boolean := false;
begin
  select * into u from public.suite_usuarios where id = public.suite_usuario_id();
  if not found then raise exception 'Inicie sesión para firmar.'; end if;
  select * into a from public.actas_institucionales where id = p_acta and colegio_id = u.colegio_id;
  if not found then raise exception 'No se encontró el acta.'; end if;
  for f in select * from jsonb_array_elements(coalesce(a.firmantes_json, '[]'::jsonb)) loop
    mio := public.suite_firma_es_mia(f, u);
    alguno := alguno or mio;
    lista := lista || jsonb_build_object('indice', i, 'nombre', f ->> 'nombre', 'cargo', f ->> 'cargo_estamento',
      'mio', mio, 'firmado', not (coalesce(f ->> 'firma_b64', '') = '' and coalesce(jsonb_typeof(f -> 'firma'), 'null') = 'null'),
      'firma_b64', f ->> 'firma_b64', 'firma', f -> 'firma');
    i := i + 1;
  end loop;
  if u.tipo <> 'personal' and not alguno then raise exception 'Esta acta no tiene firmas pendientes a su nombre.'; end if;
  return jsonb_build_object('id', a.id, 'numero_acta', a.numero_acta, 'categoria', a.categoria_reunion,
    'dependencia', a.dependencia_o_area, 'fecha', a.fecha_reunion, 'hora_inicio', a.hora_inicio, 'hora_fin', a.hora_fin,
    'lugar', a.lugar_o_modalidad, 'orden_del_dia', a.orden_del_dia, 'desarrollo', a.desarrollo_reunion,
    'decisiones', a.decisiones_aprobadas, 'compromisos', coalesce(a.compromisos_json, '[]'::jsonb),
    'estado', a.estado_acta, 'firmantes', lista);
end $$;

create or replace function public.suite_firmar_acta(p_acta uuid, p_indice integer, p_tipo text, p_imagen text default null)
returns jsonb language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare u public.suite_usuarios%rowtype; a public.actas_institucionales%rowtype; f jsonb; firma jsonb; v_hex text;
begin
  select * into u from public.suite_usuarios where id = public.suite_usuario_id();
  if not found then raise exception 'Inicie sesión para firmar.'; end if;
  select * into a from public.actas_institucionales where id = p_acta and colegio_id = u.colegio_id for update;
  if not found then raise exception 'No se encontró el acta.'; end if;
  if a.estado_acta = 'Cerrada y Sellada' then raise exception 'El acta ya está cerrada y sellada.'; end if;
  f := coalesce(a.firmantes_json, '[]'::jsonb) -> p_indice;
  if f is null then raise exception 'Firmante no válido.'; end if;
  if not public.suite_firma_es_mia(f, u) then raise exception 'Esta firma no le corresponde.'; end if;
  if not public.suite_firma_pendiente(f) then raise exception 'Esta firma ya está registrada.'; end if;
  if p_tipo not in ('manuscrita', 'electronica') then raise exception 'Tipo de firma no válido.'; end if;
  if p_tipo = 'manuscrita' and (p_imagen is null or p_imagen !~ '^data:image/png;base64,[A-Za-z0-9+/=]+$' or length(p_imagen) > 400000) then
    raise exception 'La firma dibujada no es válida.';
  end if;
  v_hex := upper(encode(digest(p_acta::text || '|' || p_indice || '|' || u.id::text || '|' || clock_timestamp()::text, 'sha256'), 'hex'));
  firma := jsonb_build_object('tipo', p_tipo, 'firmado_por', u.nombre, 'cargo', coalesce(u.cargo, f ->> 'cargo_estamento'),
    'fecha', to_char(now() at time zone 'America/Bogota', 'YYYY-MM-DD"T"HH24:MI:SS'),
    'codigo', substr(v_hex, 1, 4) || '-' || substr(v_hex, 5, 4) || '-' || substr(v_hex, 9, 4));
  f := f || jsonb_build_object('firma', firma);
  if p_tipo = 'manuscrita' then f := f || jsonb_build_object('firma_b64', p_imagen); end if;
  update public.actas_institucionales set firmantes_json = jsonb_set(firmantes_json, array[p_indice::text], f) where id = p_acta;
  update public.suite_notificaciones set leida_en = now()
   where origen = 'acta' and origen_id = p_acta::text and para_tipo = f ->> 'para_tipo' and para = f ->> 'para' and leida_en is null;
  if coalesce(a.creada_por, '') <> '' then
    perform public.suite_notificar_interno(a.colegio_id, 'personal',
      (select p.documento from public.suite_usuarios p where p.colegio_id = a.colegio_id and p.tipo = 'personal' and p.nombre = a.creada_por limit 1),
      'Firmaron un acta', coalesce(f ->> 'nombre', u.nombre) || ' firmó el acta ' || coalesce(a.numero_acta, ''),
      'actas.html', 'firma', 'acta_firmada', p_acta::text, u.nombre);
  end if;
  return firma;
end $$;

-- ---------------------------------------------------------------------------
-- 3. AULA VIRTUAL: tareas, materiales y anuncios · entregas y calificaciones
-- ---------------------------------------------------------------------------
create table if not exists public.aula_tareas (
  id                uuid primary key default gen_random_uuid(),
  colegio_id        text not null,
  anio              integer,
  curso             text not null,
  asignatura        text not null,
  tipo              text not null default 'tarea' check (tipo in ('tarea', 'material', 'anuncio')),
  titulo            text not null,
  instrucciones     text,
  enlace            text,
  fecha_entrega     timestamptz,
  nota_maxima       numeric default 5,
  periodo           text,
  publicada         boolean not null default true,
  docente_nombre    text,
  docente_documento text,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);
create index if not exists aula_tareas_curso_idx on public.aula_tareas (colegio_id, curso, asignatura, created_at desc);

create table if not exists public.aula_entregas (
  id                uuid primary key default gen_random_uuid(),
  colegio_id        text not null,
  tarea_id          uuid not null references public.aula_tareas (id) on delete cascade,
  documento         text not null,
  estudiante_nombre text,
  curso             text,
  texto             text,
  enlace            text,
  estado            text not null default 'Entregada' check (estado in ('Entregada', 'Calificada', 'Devuelta')),
  entregada_en      timestamptz not null default now(),
  nota              numeric check (nota is null or (nota >= 0 and nota <= 100)),
  comentario        text,
  calificada_por    text,
  calificada_en     timestamptz,
  unique (tarea_id, documento)
);
create index if not exists aula_entregas_doc_idx on public.aula_entregas (colegio_id, documento);

alter table public.aula_tareas enable row level security;
alter table public.aula_entregas enable row level security;
drop policy if exists suite_personal on public.aula_tareas;
create policy suite_personal on public.aula_tareas for all to anon, authenticated
  using ((select public.suite_es_personal())) with check ((select public.suite_es_personal()));
drop policy if exists suite_alumnos_lectura on public.aula_tareas;
create policy suite_alumnos_lectura on public.aula_tareas for select to anon, authenticated
  using (publicada and (select public.suite_rol()) in ('estudiante', 'acudiente') and curso in (select public.suite_mis_cursos()));
drop policy if exists suite_personal on public.aula_entregas;
create policy suite_personal on public.aula_entregas for all to anon, authenticated
  using ((select public.suite_es_personal())) with check ((select public.suite_es_personal()));
drop policy if exists suite_alumnos_lectura on public.aula_entregas;
create policy suite_alumnos_lectura on public.aula_entregas for select to anon, authenticated
  using ((select public.suite_rol()) in ('estudiante', 'acudiente') and documento in (select public.suite_mis_estudiantes()));
drop policy if exists suite_alumnos_entrega on public.aula_entregas;
create policy suite_alumnos_entrega on public.aula_entregas for insert to anon, authenticated
  with check ((select public.suite_rol()) = 'estudiante' and documento in (select public.suite_mis_estudiantes())
              and tarea_id in (select t.id from public.aula_tareas t where t.tipo = 'tarea' and t.publicada and t.curso in (select public.suite_mis_cursos())));
drop policy if exists suite_alumnos_reentrega on public.aula_entregas;
create policy suite_alumnos_reentrega on public.aula_entregas for update to anon, authenticated
  using ((select public.suite_rol()) = 'estudiante' and documento in (select public.suite_mis_estudiantes()))
  with check ((select public.suite_rol()) = 'estudiante' and documento in (select public.suite_mis_estudiantes()));
grant select, insert, update, delete on public.aula_tareas, public.aula_entregas to anon, authenticated;

-- El estudiante solo entrega: nunca se pone nota ni cambia la de otro
create or replace function public.suite_proteger_entrega()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_nombre text; v_curso text;
begin
  if public.suite_rol() = 'estudiante' then
    if tg_op = 'UPDATE' then
      if old.estado = 'Calificada' then raise exception 'Esta tarea ya fue calificada: ya no se puede cambiar la entrega.'; end if;
      new.tarea_id := old.tarea_id; new.documento := old.documento; new.colegio_id := old.colegio_id;
    end if;
    select coalesce(e.nombre_completo, trim(concat_ws(' ', e.apellidos, e.nombres))), e.curso into v_nombre, v_curso
      from public.core_estudiantes e where e.documento = new.documento
       and e.colegio_id = (select colegio_id from public.suite_usuarios where id = public.suite_usuario_id());
    new.estudiante_nombre := v_nombre; new.curso := v_curso;
    new.estado := 'Entregada'; new.entregada_en := now();
    new.nota := null; new.comentario := case when tg_op = 'UPDATE' then old.comentario end;
    new.calificada_por := null; new.calificada_en := null;
  end if;
  return new;
end $$;
drop trigger if exists suite_proteger_entrega on public.aula_entregas;
create trigger suite_proteger_entrega before insert or update on public.aula_entregas
  for each row execute function public.suite_proteger_entrega();

-- Avisos: tarea o anuncio nuevo → estudiantes del curso
create or replace function public.suite_aviso_tarea()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare r record;
begin
  if not new.publicada or new.tipo = 'material' then return new; end if;
  for r in select documento from public.core_estudiantes
            where colegio_id = new.colegio_id and curso = new.curso and coalesce(estado, 'Activo') = 'Activo' loop
    perform public.suite_notificar_interno(new.colegio_id, 'estudiante', r.documento,
      case when new.tipo = 'tarea' then 'Nueva tarea · ' else 'Anuncio · ' end || new.asignatura,
      new.titulo || case when new.fecha_entrega is not null
        then ' · Entrega: ' || to_char(new.fecha_entrega at time zone 'America/Bogota', 'DD/MM HH24:MI') else '' end,
      'estudiante.html?tarea=' || new.id::text, 'tarea', 'tarea', new.id::text, new.docente_nombre);
  end loop;
  return new;
exception when others then
  return new;
end $$;
drop trigger if exists suite_aviso_tarea on public.aula_tareas;
create trigger suite_aviso_tarea after insert on public.aula_tareas
  for each row execute function public.suite_aviso_tarea();

-- Avisos: entrega nueva → docente · calificación → estudiante
create or replace function public.suite_aviso_entrega()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare t public.aula_tareas%rowtype;
begin
  select * into t from public.aula_tareas where id = new.tarea_id;
  if not found then return new; end if;
  if tg_op = 'INSERT' or (tg_op = 'UPDATE' and new.estado = 'Entregada' and new.entregada_en is distinct from old.entregada_en) then
    perform public.suite_notificar_interno(t.colegio_id, 'personal', t.docente_documento,
      'Nueva entrega · ' || t.asignatura || ' ' || t.curso, coalesce(new.estudiante_nombre, new.documento) || ' entregó "' || t.titulo || '"',
      'aula.html?tarea=' || t.id::text, 'tarea', 'entrega', new.id::text, new.estudiante_nombre);
  elsif tg_op = 'UPDATE' and new.estado in ('Calificada', 'Devuelta') and (old.estado is distinct from new.estado or old.nota is distinct from new.nota) then
    perform public.suite_notificar_interno(t.colegio_id, 'estudiante', new.documento,
      case when new.estado = 'Calificada' then 'Tarea calificada · ' else 'Tarea devuelta para corregir · ' end || t.asignatura,
      t.titulo || case when new.nota is not null then ' · Nota: ' || to_char(new.nota, 'FM990.0') else '' end,
      'estudiante.html?tarea=' || t.id::text, 'tarea', 'calificacion', new.id::text, new.calificada_por);
  end if;
  return new;
exception when others then
  return new;
end $$;
drop trigger if exists suite_aviso_entrega on public.aula_entregas;
create trigger suite_aviso_entrega after insert or update on public.aula_entregas
  for each row execute function public.suite_aviso_entrega();

-- Funciones que la plataforma llama
grant execute on function public.suite_login_estudiante(text, text, text) to anon, authenticated;
grant execute on function public.suite_staff_acceso_alumno(text, text) to anon, authenticated;
grant execute on function public.suite_staff_claves_curso(text, boolean) to anon, authenticated;
grant execute on function public.suite_staff_accesos_alumnos() to anon, authenticated;

notify pgrst, 'reload schema';
