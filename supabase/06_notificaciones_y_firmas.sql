-- ============================================================================
--  SUITE ESCOLAR · 06 · Notificaciones para todos + firmas por solicitud
-- ----------------------------------------------------------------------------
--  Qué hace:
--   1. NOTIFICACIONES (campanita en la barra superior) para el personal, las
--      familias y los estudiantes:
--        · Actas pendientes por firmar (y recordatorios a quien no ha firmado).
--        · Comunicados, circulares y citaciones nuevos → a las familias.
--        · Mensajes de las familias → al docente al que le escribieron.
--        · Remisiones nuevas → a Orientación.
--   2. FIRMAS DE ACTAS POR SOLICITUD: cada involucrado (docente, estudiante o
--      acudiente) firma desde su cuenta, a mano o electrónicamente.
--   3. FIRMAS DE DOCUMENTOS (p. ej. el consolidado del estudiante).
--
--  Orden: después de 05. Supabase → SQL Editor → pegar todo → Run.
--  Es seguro ejecutarlo varias veces. No borra datos.
-- ============================================================================

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------------
-- 1. Tabla de notificaciones (solo se usa por funciones: nadie la lee directo)
-- ---------------------------------------------------------------------------
create table if not exists public.suite_notificaciones (
  id          uuid primary key default gen_random_uuid(),
  colegio_id  text not null,
  para_tipo   text not null check (para_tipo in ('personal', 'familia', 'rol')),
  para        text not null,          -- documento del personal, documento del estudiante o rol
  categoria   text not null default 'general',
  titulo      text not null,
  mensaje     text,
  enlace      text,
  origen      text,
  origen_id   text,
  creada_por  text,
  leida_en    timestamptz,
  created_at  timestamptz not null default now()
);
create index if not exists suite_notif_para_idx   on public.suite_notificaciones (colegio_id, para_tipo, para, created_at desc);
create index if not exists suite_notif_origen_idx on public.suite_notificaciones (origen, origen_id);
alter table public.suite_notificaciones enable row level security;
revoke all on public.suite_notificaciones from anon, authenticated;

-- Enlaces permitidos: solo páginas de la plataforma (nada de javascript: ni sitios externos)
create or replace function public.suite_enlace_seguro(p text)
returns text language sql immutable as $$
  select case when p ~ '^[a-z0-9_-]+\.html(\?[A-Za-z0-9_=&%.-]*)?$' then p else null end;
$$;

-- Crea una notificación (uso interno de las funciones y disparadores)
create or replace function public.suite_notificar_interno(
  p_colegio text, p_para_tipo text, p_para text, p_titulo text, p_mensaje text,
  p_enlace text, p_categoria text, p_origen text, p_origen_id text, p_creada_por text)
returns void language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  if coalesce(trim(p_para), '') = '' or coalesce(trim(p_titulo), '') = '' then return; end if;
  insert into public.suite_notificaciones (colegio_id, para_tipo, para, titulo, mensaje, enlace, categoria, origen, origen_id, creada_por)
  values (coalesce(p_colegio, 'tomas-carrasquilla-ied'), p_para_tipo, trim(p_para), left(p_titulo, 200), left(p_mensaje, 600),
          public.suite_enlace_seguro(p_enlace), coalesce(p_categoria, 'general'), p_origen, p_origen_id, p_creada_por);
end $$;
revoke execute on function public.suite_notificar_interno(text, text, text, text, text, text, text, text, text, text) from public, anon, authenticated;

-- ¿La notificación n es para el usuario u?
create or replace function public.suite_notif_es_mia(n public.suite_notificaciones, u public.suite_usuarios)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select n.colegio_id = u.colegio_id and (
    (u.tipo = 'personal' and ((n.para_tipo = 'personal' and n.para = u.documento) or (n.para_tipo = 'rol' and n.para = u.rol))) or
    (u.tipo = 'familia' and n.para_tipo = 'familia' and n.para in (select f.documento_estudiante from public.suite_familia_estudiantes f where f.usuario_id = u.id)));
$$;

-- Mis notificaciones (las más recientes primero) y cuántas sin leer
create or replace function public.suite_mis_notificaciones(p_limite integer default 40)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare u public.suite_usuarios%rowtype;
begin
  select * into u from public.suite_usuarios where id = public.suite_usuario_id();
  if not found then return jsonb_build_object('sin_leer', 0, 'items', '[]'::jsonb); end if;
  return (
    with mias as (
      select n.* from public.suite_notificaciones n
       where n.colegio_id = u.colegio_id and public.suite_notif_es_mia(n, u)
    ), ultimas as (
      select id, categoria, titulo, mensaje, enlace, origen, origen_id, creada_por, leida_en, created_at
        from mias order by created_at desc limit greatest(1, least(coalesce(p_limite, 40), 200))
    )
    select jsonb_build_object(
      'sin_leer', (select count(*) from mias where leida_en is null),
      'items', coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from ultimas x), '[]'::jsonb))
  );
end $$;

-- Marcar como leídas (p_ids nulo = todas las mías)
create or replace function public.suite_notificaciones_leidas(p_ids uuid[] default null)
returns integer language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare u public.suite_usuarios%rowtype; v integer;
begin
  select * into u from public.suite_usuarios where id = public.suite_usuario_id();
  if not found then return 0; end if;
  update public.suite_notificaciones n set leida_en = now()
   where n.leida_en is null and n.colegio_id = u.colegio_id
     and (p_ids is null or n.id = any (p_ids))
     and public.suite_notif_es_mia(n, u);
  get diagnostics v = row_count;
  return v;
end $$;

-- El personal puede enviar una notificación a una persona, a una familia o a un rol
create or replace function public.suite_notificar(
  p_para_tipo text, p_para text, p_titulo text, p_mensaje text default null, p_enlace text default null,
  p_categoria text default 'general', p_origen text default null, p_origen_id text default null)
returns boolean language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare u public.suite_usuarios%rowtype;
begin
  select * into u from public.suite_usuarios where id = public.suite_usuario_id();
  if not found or u.tipo <> 'personal' then raise exception 'Solo el personal del colegio puede enviar notificaciones.'; end if;
  if p_para_tipo not in ('personal', 'familia', 'rol') then raise exception 'Destinatario no válido.'; end if;
  perform public.suite_notificar_interno(u.colegio_id, p_para_tipo, p_para, p_titulo, p_mensaje, p_enlace, p_categoria, p_origen, p_origen_id, u.nombre);
  return true;
end $$;

-- Personal del colegio (para elegir quién firma un acta)
create or replace function public.suite_personal_lista()
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare u public.suite_usuarios%rowtype;
begin
  select * into u from public.suite_usuarios where id = public.suite_usuario_id();
  if not found or u.tipo <> 'personal' then raise exception 'Solo el personal del colegio.'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('nombre', p.nombre, 'documento', p.documento, 'rol', p.rol, 'cargo', p.cargo) order by p.nombre)
                     from public.suite_usuarios p
                    where p.colegio_id = u.colegio_id and p.tipo = 'personal' and p.activo), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------------------
-- 2. Avisos automáticos
-- ---------------------------------------------------------------------------
create or replace function public.suite_colegio_actual()
returns text language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select colegio_id from public.suite_usuarios where id = public.suite_usuario_id()), 'tomas-carrasquilla-ied');
$$;

-- Comunicado, circular o citación nuevos → familias del curso (o del estudiante citado)
create or replace function public.suite_aviso_comunicado()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_col text := public.suite_colegio_actual(); v_tit text; r record;
begin
  v_tit := case when lower(coalesce(new.tipo, '')) like '%citac%' then 'Nueva citación'
                when lower(coalesce(new.tipo, '')) like '%circular%' then 'Nueva circular'
                else 'Nuevo comunicado' end;
  if coalesce(new.destino_codigo, 'TODOS') = 'TODOS' then
    for r in select documento from public.core_estudiantes
              where colegio_id = v_col and curso = new.curso and coalesce(estado, 'Activo') = 'Activo' loop
      perform public.suite_notificar_interno(v_col, 'familia', r.documento, v_tit, new.asunto, 'conectaescolar.html',
                                             'comunicado', 'comunicado', new.id::text, new.docente);
    end loop;
  else
    perform public.suite_notificar_interno(v_col, 'familia', new.destino_codigo, v_tit, new.asunto, 'conectaescolar.html',
                                           'comunicado', 'comunicado', new.id::text, new.docente);
  end if;
  return new;
exception when others then
  return new; -- un aviso nunca impide publicar el comunicado
end $$;
drop trigger if exists suite_aviso_comunicado on public.comunicados;
create trigger suite_aviso_comunicado after insert on public.comunicados
  for each row execute function public.suite_aviso_comunicado();

-- Mensaje de una familia → el docente al que le escribió (o el director de grupo)
create or replace function public.suite_aviso_mensaje_padre()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_col text := public.suite_colegio_actual(); v_nombre text; v_doc text;
begin
  v_nombre := nullif(trim(coalesce(new.docente_destino, '')), '');
  if v_nombre is null or v_nombre ilike '%director%' or v_nombre ilike 'docente' then
    select d.docente_nombre into v_nombre from public.obs_directores_grupo d
     where d.colegio_id = v_col and coalesce(d.grupo, d.curso) = new.curso limit 1;
  end if;
  select p.documento into v_doc from public.suite_usuarios p
   where p.colegio_id = v_col and p.tipo = 'personal' and p.activo
     and upper(regexp_replace(trim(p.nombre), '\s+', ' ', 'g')) = upper(regexp_replace(trim(coalesce(v_nombre, '')), '\s+', ' ', 'g'))
   limit 1;
  if v_doc is not null then
    perform public.suite_notificar_interno(v_col, 'personal', v_doc, 'Mensaje de una familia',
      coalesce(new.acudiente, 'Acudiente') || ' (' || coalesce(new.estudiante, '') || ', ' || coalesce(new.curso, '') || '): ' || left(coalesce(new.texto, ''), 160),
      'conectaescolar.html', 'mensaje', 'mensaje_padre', new.id::text, new.acudiente);
  end if;
  return new;
exception when others then
  return new;
end $$;
drop trigger if exists suite_aviso_mensaje_padre on public.mensajes_padres;
create trigger suite_aviso_mensaje_padre after insert on public.mensajes_padres
  for each row execute function public.suite_aviso_mensaje_padre();

-- Remisión nueva → Orientación
do $$
begin
  if to_regclass('public.orientacion_remisiones') is not null then
    execute $f$
      create or replace function public.suite_aviso_remision()
      returns trigger language plpgsql security definer set search_path = public, pg_temp as $b$
      begin
        perform public.suite_notificar_interno(new.colegio_id, 'rol', 'orientacion', 'Nueva remisión a Orientación',
          coalesce(new.estudiante_nombre, '') || ' (' || coalesce(new.curso, '') || ') · ' || coalesce(new.motivo, '') ||
          case when new.prioridad in ('Alta', 'Urgente') then ' · Prioridad ' || new.prioridad else '' end,
          'remisiones.html?doc=' || coalesce(new.documento, ''), 'remision', 'remision', new.id::text, new.remitido_por);
        return new;
      exception when others then
        return new;
      end $b$;
    $f$;
    execute 'drop trigger if exists suite_aviso_remision on public.orientacion_remisiones';
    execute 'create trigger suite_aviso_remision after insert on public.orientacion_remisiones for each row execute function public.suite_aviso_remision()';
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 3. Actas: pedir firmas, ver el acta para firmar y firmar
--    firmantes_json[i] = { nombre, cargo_estamento, para_tipo ('personal'|'familia'), para (documento),
--                          firma_b64 (firma a mano), firma { tipo, firmado_por, fecha, codigo } }
-- ---------------------------------------------------------------------------
alter table public.actas_institucionales add column if not exists creada_por text;

create or replace function public.suite_firma_pendiente(f jsonb)
returns boolean language sql immutable as $$
  select coalesce(f ->> 'para', '') <> '' and f ->> 'para_tipo' in ('personal', 'familia')
     and coalesce(f ->> 'firma_b64', '') = '' and coalesce(jsonb_typeof(f -> 'firma'), 'null') = 'null';
$$;

-- Envía (o reenvía) la notificación a cada involucrado que aún no firma
create or replace function public.suite_solicitar_firmas(p_acta uuid)
returns integer language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare u public.suite_usuarios%rowtype; a public.actas_institucionales%rowtype; f jsonb; n integer := 0;
begin
  select * into u from public.suite_usuarios where id = public.suite_usuario_id();
  if not found or u.tipo <> 'personal' then raise exception 'Solo el personal del colegio.'; end if;
  select * into a from public.actas_institucionales where id = p_acta and colegio_id = u.colegio_id;
  if not found then raise exception 'No se encontró el acta.'; end if;
  for f in select * from jsonb_array_elements(coalesce(a.firmantes_json, '[]'::jsonb)) loop
    if public.suite_firma_pendiente(f) then
      -- Un solo aviso vigente por persona y acta
      delete from public.suite_notificaciones
       where origen = 'acta' and origen_id = p_acta::text and para_tipo = f ->> 'para_tipo' and para = f ->> 'para' and leida_en is null;
      perform public.suite_notificar_interno(u.colegio_id, f ->> 'para_tipo', f ->> 'para', 'Acta pendiente por firmar',
        coalesce(a.numero_acta, 'Acta') || ' · ' || coalesce(a.dependencia_o_area, '') || ' (' || coalesce(a.fecha_reunion::text, '') || ')' ||
        case when f ->> 'para_tipo' = 'familia' then ' · Firma como: ' || coalesce(f ->> 'nombre', '') else '' end,
        'firmar.html?acta=' || p_acta::text, 'firma', 'acta', p_acta::text, u.nombre);
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;

-- El acta para quien debe firmarla (personal del colegio o la familia del estudiante involucrado)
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
    mio := (u.tipo = 'personal' and f ->> 'para_tipo' = 'personal' and f ->> 'para' = u.documento)
        or (u.tipo = 'familia' and f ->> 'para_tipo' = 'familia'
            and f ->> 'para' in (select x.documento_estudiante from public.suite_familia_estudiantes x where x.usuario_id = u.id));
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

-- Firmar (a mano: p_imagen PNG; electrónica: sin imagen, con código de verificación)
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
  if not ((u.tipo = 'personal' and f ->> 'para_tipo' = 'personal' and f ->> 'para' = u.documento)
       or (u.tipo = 'familia' and f ->> 'para_tipo' = 'familia'
           and f ->> 'para' in (select x.documento_estudiante from public.suite_familia_estudiantes x where x.usuario_id = u.id))) then
    raise exception 'Esta firma no le corresponde.';
  end if;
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
  -- Aviso a quien levantó el acta
  if coalesce(a.creada_por, '') <> '' then
    perform public.suite_notificar_interno(a.colegio_id, 'personal',
      (select p.documento from public.suite_usuarios p where p.colegio_id = a.colegio_id and p.tipo = 'personal' and p.nombre = a.creada_por limit 1),
      'Firmaron un acta', coalesce(f ->> 'nombre', u.nombre) || ' firmó el acta ' || coalesce(a.numero_acta, ''),
      'actas.html', 'firma', 'acta_firmada', p_acta::text, u.nombre);
  end if;
  return firma;
end $$;

-- ---------------------------------------------------------------------------
-- 4. Firmas de otros documentos (consolidado del estudiante, etc.)
-- ---------------------------------------------------------------------------
create table if not exists public.documentos_firmas (
  id          uuid primary key default gen_random_uuid(),
  colegio_id  text not null,
  tipo        text not null,
  referencia  text not null,
  firmas      jsonb not null default '[]'::jsonb,
  updated_at  timestamptz not null default now(),
  unique (colegio_id, tipo, referencia)
);
alter table public.documentos_firmas enable row level security;
drop policy if exists suite_personal on public.documentos_firmas;
create policy suite_personal on public.documentos_firmas for all to anon, authenticated
  using ((select public.suite_es_personal())) with check ((select public.suite_es_personal()));
grant select, insert, update, delete on public.documentos_firmas to anon, authenticated;

-- Funciones que la plataforma llama
grant execute on function public.suite_mis_notificaciones(integer) to anon, authenticated;
grant execute on function public.suite_notificaciones_leidas(uuid[]) to anon, authenticated;
grant execute on function public.suite_notificar(text, text, text, text, text, text, text, text) to anon, authenticated;
grant execute on function public.suite_personal_lista() to anon, authenticated;
grant execute on function public.suite_solicitar_firmas(uuid) to anon, authenticated;
grant execute on function public.suite_acta_para_firmar(uuid) to anon, authenticated;
grant execute on function public.suite_firmar_acta(uuid, integer, text, text) to anon, authenticated;

notify pgrst, 'reload schema';
