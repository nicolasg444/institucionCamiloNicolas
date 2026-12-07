-- =====================================================================
--  SUITE ESCOLAR · 02 · Cuentas individuales y seguridad de los datos
-- ---------------------------------------------------------------------
--  Qué hace:
--   • Cada persona entra con SU documento y SU contraseña.
--   • Rectoría crea las cuentas del personal desde la plataforma
--     (módulo "Usuarios y accesos") y entrega un código de activación.
--   • Las familias crean su propia cuenta con el documento del
--     estudiante + el código que entrega el colegio.
--   • La base de datos solo responde según el perfil (seguridad por filas):
--     una familia solo ve a sus hijos; un visitante no ve nada.
--
--  Orden:  1) 01_tablas_y_sincronizacion.sql   2) este archivo
--          3) crear la cuenta de rectoría (última sección, editar y ejecutar)
--  Es seguro ejecutarlo varias veces. Para deshacer: sección REVERTIR.
-- =====================================================================

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------
-- 1. TABLAS DE CUENTAS (nadie las lee directamente: solo por funciones)
-- ---------------------------------------------------------------------
create table if not exists public.suite_usuarios (
  id              uuid primary key default gen_random_uuid(),
  colegio_id      text not null default 'tomas-carrasquilla-ied',
  tipo            text not null check (tipo in ('personal', 'familia')),
  rol             text not null check (rol in ('directivo', 'orientacion', 'docente', 'acudiente')),
  documento       text not null,
  nombre          text not null,
  correo          text,
  telefono        text,
  parentesco      text,
  clave_hash      text,
  codigo          text,
  codigo_expira   timestamptz,
  activo          boolean not null default true,
  intentos        integer not null default 0,
  bloqueado_hasta timestamptz,
  creado_por      text,
  created_at      timestamptz not null default now(),
  ultimo_ingreso  timestamptz,
  unique (colegio_id, tipo, documento)
);

-- Cargo visible (Rector(a), Coordinador(a), Secretaría, Administrador(a) del sistema, Docente, Orientación)
alter table public.suite_usuarios add column if not exists cargo text;
update public.suite_usuarios set cargo = case rol when 'directivo' then 'Directivo(a)' when 'docente' then 'Docente'
  when 'orientacion' then 'Orientación' else 'Acudiente' end where cargo is null;
-- Un mismo correo no puede pertenecer a dos cuentas del personal (se usa para entrar)
do $$ begin
  create unique index if not exists suite_usuarios_correo_uq on public.suite_usuarios (colegio_id, lower(correo))
    where tipo = 'personal' and correo is not null;
exception when unique_violation then
  raise notice 'Hay correos repetidos en cuentas del personal: corríjalos y vuelva a ejecutar.';
end $$;

-- Código de emergencia para recuperar el acceso de administración
create table if not exists public.suite_recuperacion (
  colegio_id      text primary key,
  codigo_hash     text not null,
  creado_por      text,
  created_at      timestamptz not null default now(),
  intentos        integer not null default 0,
  bloqueado_hasta timestamptz
);

create table if not exists public.suite_familia_estudiantes (
  usuario_id           uuid not null references public.suite_usuarios (id) on delete cascade,
  colegio_id           text not null default 'tomas-carrasquilla-ied',
  documento_estudiante text not null,
  created_at           timestamptz not null default now(),
  primary key (usuario_id, documento_estudiante)
);

create table if not exists public.suite_codigos_estudiante (
  colegio_id           text not null default 'tomas-carrasquilla-ied',
  documento_estudiante text not null,
  codigo               text not null,
  intentos             integer not null default 0,
  bloqueado_hasta      timestamptz,
  created_at           timestamptz not null default now(),
  primary key (colegio_id, documento_estudiante)
);

create table if not exists public.suite_sesiones (
  token_hash text primary key,
  usuario_id uuid not null references public.suite_usuarios (id) on delete cascade,
  expira     timestamptz not null,
  creada     timestamptz not null default now()
);
create index if not exists suite_sesiones_usuario_idx on public.suite_sesiones (usuario_id);

alter table public.suite_usuarios            enable row level security;
alter table public.suite_familia_estudiantes enable row level security;
alter table public.suite_codigos_estudiante  enable row level security;
alter table public.suite_sesiones            enable row level security;
alter table public.suite_recuperacion        enable row level security;
revoke all on public.suite_usuarios, public.suite_familia_estudiantes,
              public.suite_codigos_estudiante, public.suite_sesiones, public.suite_recuperacion from anon, authenticated;

-- ---------------------------------------------------------------------
-- 2. FUNCIONES INTERNAS
-- ---------------------------------------------------------------------

-- Usuario de la sesión actual (lee la cabecera x-suite-token que envía la plataforma)
create or replace function public.suite_usuario_id()
returns uuid language sql stable security definer set search_path = public, extensions, pg_temp as $$
  select s.usuario_id
    from public.suite_sesiones s
    join public.suite_usuarios u on u.id = s.usuario_id
   where s.token_hash = encode(digest(coalesce(
           nullif(current_setting('request.headers', true), '')::json ->> 'x-suite-token', ''), 'sha256'), 'hex')
     and s.expira > now()
     and u.activo;
$$;

create or replace function public.suite_rol()
returns text language sql stable security definer set search_path = public, pg_temp as $$
  select rol from public.suite_usuarios where id = public.suite_usuario_id();
$$;

create or replace function public.suite_es_personal()
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(public.suite_rol() in ('directivo', 'orientacion', 'docente'), false);
$$;

create or replace function public.suite_mis_estudiantes()
returns setof text language sql stable security definer set search_path = public, pg_temp as $$
  select documento_estudiante from public.suite_familia_estudiantes where usuario_id = public.suite_usuario_id();
$$;

-- Código legible (sin letras confusas como O/0 o I/1)
create or replace function public.suite_generar_codigo()
returns text language plpgsql volatile set search_path = public, extensions, pg_temp as $$
declare
  alfabeto constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  b bytea := gen_random_bytes(6);
  r text := '';
begin
  for i in 0..5 loop
    r := r || substr(alfabeto, (get_byte(b, i) % 32) + 1, 1);
  end loop;
  return r;
end $$;

create or replace function public.suite_validar_clave(p_clave text)
returns void language plpgsql immutable as $$
begin
  if length(coalesce(p_clave, '')) < 6 then
    raise exception 'La contraseña debe tener al menos 6 caracteres.';
  end if;
end $$;

-- Datos de la sesión que recibe el navegador
create or replace function public.suite_datos_usuario(p_usuario uuid)
returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'usuario', jsonb_build_object('id', u.id, 'nombre', u.nombre, 'rol', u.rol, 'tipo', u.tipo, 'cargo', u.cargo,
                                  'documento', u.documento, 'correo', u.correo),
    'estudiantes', coalesce((
      select jsonb_agg(jsonb_build_object(
               'documento', e.documento,
               'nombre', coalesce(e.nombre_completo, trim(concat_ws(' ', e.apellidos, e.nombres))),
               'curso', e.curso, 'grado', e.grado) order by e.curso, e.nombre_completo)
        from public.suite_familia_estudiantes f
        join public.core_estudiantes e
          on e.documento = f.documento_estudiante and e.colegio_id = f.colegio_id
       where f.usuario_id = u.id
         and coalesce(e.estado, e.estado_matricula, 'Activo') = 'Activo'), '[]'::jsonb))
  from public.suite_usuarios u where u.id = p_usuario;
$$;

-- Crea una sesión de 12 horas y devuelve el token (solo se guarda su huella)
create or replace function public.suite_abrir_sesion(p_usuario uuid)
returns jsonb language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  v_token text := encode(gen_random_bytes(32), 'hex');
  v_expira timestamptz := now() + interval '12 hours';
begin
  delete from public.suite_sesiones where expira < now();
  insert into public.suite_sesiones (token_hash, usuario_id, expira)
  values (encode(digest(v_token, 'sha256'), 'hex'), p_usuario, v_expira);
  update public.suite_usuarios set ultimo_ingreso = now(), intentos = 0, bloqueado_hasta = null where id = p_usuario;
  return public.suite_datos_usuario(p_usuario) || jsonb_build_object('token', v_token, 'expira', v_expira);
end $$;

create or replace function public.suite_exigir_directivo()
returns void language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if coalesce(public.suite_rol(), '') <> 'directivo' then
    raise exception 'Solo rectoría o coordinación pueden hacer esta acción.';
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 3. FUNCIONES QUE USA LA PLATAFORMA (inicio de sesión y cuentas)
-- ---------------------------------------------------------------------

-- ¿Está instalado el sistema de cuentas? (la plataforma lo consulta al abrir)
create or replace function public.suite_estado(p_colegio text)
returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('instalado', true,
    'hay_directivo', exists (select 1 from public.suite_usuarios
                             where colegio_id = p_colegio and rol = 'directivo' and activo));
$$;

create or replace function public.suite_login(p_colegio text, p_tipo text, p_documento text, p_clave text)
returns jsonb language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  u public.suite_usuarios%rowtype;
  v_doc text := trim(coalesce(p_documento, ''));
  v_estudiante text;
  v_hay boolean := false;
  v_bloqueadas boolean := true;
begin
  -- FAMILIAS: entran con el documento del estudiante (o con la cédula del acudiente) + su contraseña
  if p_tipo = 'familia' then
    for u in
      select su.* from public.suite_usuarios su
       where su.colegio_id = p_colegio and su.tipo = 'familia'
         and (su.documento = v_doc
              or su.id in (select f.usuario_id from public.suite_familia_estudiantes f
                            where f.colegio_id = p_colegio and f.documento_estudiante = v_doc))
       order by su.ultimo_ingreso desc nulls last
    loop
      v_hay := true;
      continue when not u.activo or u.clave_hash is null;
      continue when u.bloqueado_hasta is not null and u.bloqueado_hasta > now();
      v_bloqueadas := false;
      if u.clave_hash = crypt(p_clave, u.clave_hash) then
        v_estudiante := case when u.documento = v_doc then null else v_doc end;
        return public.suite_abrir_sesion(u.id) || jsonb_build_object('estudiante_actual', v_estudiante);
      end if;
    end loop;
    if not v_hay then
      return jsonb_build_object('error', 'Documento o contraseña incorrectos. Si es la primera vez, use "Soy familia nueva".');
    end if;
    -- Intento fallido: cuenta para todas las cuentas de ese estudiante
    update public.suite_usuarios su
       set intentos = su.intentos + 1,
           bloqueado_hasta = case when su.intentos + 1 >= 5 then now() + interval '15 minutes' end
     where su.colegio_id = p_colegio and su.tipo = 'familia'
       and (su.documento = v_doc or su.id in (select f.usuario_id from public.suite_familia_estudiantes f
                                               where f.colegio_id = p_colegio and f.documento_estudiante = v_doc));
    if v_bloqueadas then
      return jsonb_build_object('error', 'Demasiados intentos fallidos o cuenta desactivada. Espere 15 minutos o comuníquese con secretaría.');
    end if;
    return jsonb_build_object('error', 'Documento o contraseña incorrectos.');
  end if;

  -- PERSONAL: documento o correo
  if position('@' in v_doc) > 0 then
    select * into u from public.suite_usuarios
     where colegio_id = p_colegio and tipo = 'personal' and lower(correo) = lower(v_doc);
  else
    select * into u from public.suite_usuarios
     where colegio_id = p_colegio and tipo = 'personal' and documento = v_doc;
  end if;
  if not found then
    raise exception 'Documento o contraseña incorrectos.';
  end if;
  if not u.activo then
    raise exception 'Esta cuenta está desactivada. Comuníquese con la secretaría del colegio.';
  end if;
  if u.bloqueado_hasta is not null and u.bloqueado_hasta > now() then
    raise exception 'Demasiados intentos fallidos. Espere 15 minutos o restablezca su contraseña.';
  end if;
  if u.clave_hash is null then
    raise exception 'Su cuenta aún no está activada. Use "Activar mi cuenta" con el código que le entregaron.';
  end if;
  if u.clave_hash <> crypt(p_clave, u.clave_hash) then
    -- Se devuelve el error (sin excepción) para que el intento fallido quede registrado
    update public.suite_usuarios
       set intentos = intentos + 1,
           bloqueado_hasta = case when intentos + 1 >= 5 then now() + interval '15 minutes' end
     where id = u.id;
    return jsonb_build_object('error', 'Documento o contraseña incorrectos.');
  end if;
  return public.suite_abrir_sesion(u.id);
end $$;

-- Primera vez (o contraseña olvidada): documento + código de activación + contraseña nueva
create or replace function public.suite_activar(p_colegio text, p_tipo text, p_documento text, p_codigo text, p_clave text)
returns jsonb language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare u public.suite_usuarios%rowtype;
begin
  perform public.suite_validar_clave(p_clave);
  select * into u from public.suite_usuarios
   where colegio_id = p_colegio and tipo = p_tipo and documento = trim(p_documento);
  if not found or u.codigo is null then
    raise exception 'El documento o el código no son válidos. Verifique o pida un código nuevo.';
  end if;
  if u.bloqueado_hasta is not null and u.bloqueado_hasta > now() then
    raise exception 'Demasiados intentos fallidos. Espere 15 minutos.';
  end if;
  if upper(replace(trim(p_codigo), '-', '')) <> u.codigo then
    update public.suite_usuarios
       set intentos = intentos + 1,
           bloqueado_hasta = case when intentos + 1 >= 5 then now() + interval '15 minutes' end
     where id = u.id;
    return jsonb_build_object('error', 'El documento o el código no son válidos. Verifique o pida un código nuevo.');
  end if;
  if u.codigo_expira is not null and u.codigo_expira < now() then
    raise exception 'El código venció. Pida uno nuevo en secretaría.';
  end if;
  if not u.activo then
    raise exception 'Esta cuenta está desactivada. Comuníquese con la secretaría del colegio.';
  end if;
  update public.suite_usuarios
     set clave_hash = crypt(p_clave, gen_salt('bf', 10)), codigo = null, codigo_expira = null
   where id = u.id;
  delete from public.suite_sesiones where usuario_id = u.id;
  return public.suite_abrir_sesion(u.id);
end $$;

-- Familias: comprobar el código del estudiante antes de pedir los datos del acudiente
create or replace function public.suite_familia_verificar(p_colegio text, p_documento_estudiante text, p_codigo text)
returns jsonb language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  c public.suite_codigos_estudiante%rowtype;
  e record;
begin
  select * into c from public.suite_codigos_estudiante
   where colegio_id = p_colegio and documento_estudiante = trim(p_documento_estudiante);
  if found and c.bloqueado_hasta is not null and c.bloqueado_hasta > now() then
    raise exception 'Demasiados intentos. Espere 30 minutos o solicite ayuda en secretaría.';
  end if;
  if not found or c.codigo <> upper(replace(trim(p_codigo), '-', '')) then
    if found then
      update public.suite_codigos_estudiante
         set intentos = intentos + 1,
             bloqueado_hasta = case when intentos + 1 >= 8 then now() + interval '30 minutes' end
       where colegio_id = c.colegio_id and documento_estudiante = c.documento_estudiante;
    end if;
    return jsonb_build_object('error', 'El documento del estudiante o el código no coinciden. Revise el código que le entregó el colegio.');
  end if;
  select coalesce(nombre_completo, trim(concat_ws(' ', apellidos, nombres))) as nombre, curso,
         coalesce(estado, estado_matricula, 'Activo') as estado
    into e
    from public.core_estudiantes
   where colegio_id = p_colegio and documento = c.documento_estudiante;
  if not found or e.estado <> 'Activo' then
    raise exception 'La matrícula de este estudiante no está activa. Comuníquese con secretaría.';
  end if;
  update public.suite_codigos_estudiante set intentos = 0, bloqueado_hasta = null
   where colegio_id = c.colegio_id and documento_estudiante = c.documento_estudiante;
  return jsonb_build_object('nombre', e.nombre, 'curso', e.curso);
end $$;

-- Familias: crear la cuenta del acudiente y vincular al estudiante
drop function if exists public.suite_familia_registrar(text, text, text, text, text, text, text, text);
create or replace function public.suite_familia_registrar(
  p_colegio text, p_documento_estudiante text, p_codigo text,
  p_nombre text, p_documento text, p_telefono text, p_parentesco text, p_clave text, p_correo text default null)
returns jsonb language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  u public.suite_usuarios%rowtype;
  v_doc text := trim(p_documento_estudiante);
  v_ver jsonb;
begin
  v_ver := public.suite_familia_verificar(p_colegio, v_doc, p_codigo);
  if v_ver ? 'error' then return v_ver; end if;
  perform public.suite_validar_clave(p_clave);
  if length(trim(coalesce(p_nombre, ''))) < 5 then raise exception 'Escriba su nombre completo.'; end if;
  if length(trim(coalesce(p_documento, ''))) < 3 then raise exception 'Escriba su número de cédula.'; end if;
  if (select count(*) from public.suite_familia_estudiantes
       where colegio_id = p_colegio and documento_estudiante = v_doc) >= 4 then
    raise exception 'Este estudiante ya tiene 4 acudientes registrados. Comuníquese con secretaría.';
  end if;

  select * into u from public.suite_usuarios
   where colegio_id = p_colegio and tipo = 'familia' and documento = trim(p_documento);
  if found then
    if u.clave_hash is not null and u.clave_hash <> crypt(p_clave, u.clave_hash) then
      raise exception 'Ya existe una cuenta con esa cédula. Si es suya, ingrese con su contraseña y use "Agregar otro estudiante".';
    end if;
    if not u.activo then raise exception 'Esta cuenta está desactivada. Comuníquese con secretaría.'; end if;
    update public.suite_usuarios
       set clave_hash = coalesce(clave_hash, crypt(p_clave, gen_salt('bf', 10))),
           telefono = coalesce(nullif(trim(p_telefono), ''), telefono),
           correo = coalesce(nullif(lower(trim(p_correo)), ''), correo)
     where id = u.id;
  else
    insert into public.suite_usuarios (colegio_id, tipo, rol, cargo, documento, nombre, telefono, correo, parentesco, clave_hash, creado_por)
    values (p_colegio, 'familia', 'acudiente', 'Acudiente', trim(p_documento), upper(trim(p_nombre)), trim(p_telefono),
            nullif(lower(trim(p_correo)), ''), p_parentesco, crypt(p_clave, gen_salt('bf', 10)), 'Registro de la familia')
    returning * into u;
  end if;

  insert into public.suite_familia_estudiantes (usuario_id, colegio_id, documento_estudiante)
  values (u.id, p_colegio, v_doc) on conflict do nothing;
  return public.suite_abrir_sesion(u.id);
end $$;

-- Familias ya registradas: agregar otro hijo(a) con su código
create or replace function public.suite_familia_agregar(p_documento_estudiante text, p_codigo text)
returns jsonb language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare u public.suite_usuarios%rowtype; v_ver jsonb;
begin
  select * into u from public.suite_usuarios where id = public.suite_usuario_id();
  if not found or u.tipo <> 'familia' then raise exception 'Inicie sesión como familia.'; end if;
  v_ver := public.suite_familia_verificar(u.colegio_id, trim(p_documento_estudiante), p_codigo);
  if v_ver ? 'error' then return v_ver; end if;
  insert into public.suite_familia_estudiantes (usuario_id, colegio_id, documento_estudiante)
  values (u.id, u.colegio_id, trim(p_documento_estudiante)) on conflict do nothing;
  return public.suite_datos_usuario(u.id);
end $$;

create or replace function public.suite_mi_sesion()
returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select public.suite_datos_usuario(public.suite_usuario_id());
$$;

create or replace function public.suite_cerrar_sesion()
returns void language sql volatile security definer set search_path = public, extensions, pg_temp as $$
  delete from public.suite_sesiones
   where token_hash = encode(digest(coalesce(
           nullif(current_setting('request.headers', true), '')::json ->> 'x-suite-token', ''), 'sha256'), 'hex');
$$;

create or replace function public.suite_cambiar_clave(p_actual text, p_nueva text)
returns void language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare u public.suite_usuarios%rowtype;
begin
  select * into u from public.suite_usuarios where id = public.suite_usuario_id();
  if not found then raise exception 'Su sesión venció. Vuelva a ingresar.'; end if;
  if u.clave_hash <> crypt(p_actual, u.clave_hash) then raise exception 'La contraseña actual no es correcta.'; end if;
  perform public.suite_validar_clave(p_nueva);
  update public.suite_usuarios set clave_hash = crypt(p_nueva, gen_salt('bf', 10)) where id = u.id;
end $$;

-- ---------------------------------------------------------------------
-- 4. ADMINISTRACIÓN (solo directivos; módulo "Usuarios y accesos")
-- ---------------------------------------------------------------------
create or replace function public.suite_admin_usuarios()
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_colegio text;
begin
  perform public.suite_exigir_directivo();
  select colegio_id into v_colegio from public.suite_usuarios where id = public.suite_usuario_id();
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', u.id, 'tipo', u.tipo, 'rol', u.rol, 'cargo', u.cargo, 'documento', u.documento, 'nombre', u.nombre,
      'correo', u.correo, 'telefono', u.telefono, 'parentesco', u.parentesco, 'activo', u.activo,
      'activada', u.clave_hash is not null, 'codigo', u.codigo, 'ultimo_ingreso', u.ultimo_ingreso,
      'created_at', u.created_at,
      'estudiantes', (select coalesce(jsonb_agg(f.documento_estudiante), '[]'::jsonb)
                        from public.suite_familia_estudiantes f where f.usuario_id = u.id))
      order by u.tipo desc, u.nombre)
    from public.suite_usuarios u where u.colegio_id = v_colegio), '[]'::jsonb);
end $$;

drop function if exists public.suite_admin_guardar_usuario(uuid, text, text, text, text, text);
create or replace function public.suite_admin_guardar_usuario(
  p_id uuid, p_nombre text, p_documento text, p_rol text, p_correo text, p_telefono text, p_cargo text default null)
returns jsonb language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  yo public.suite_usuarios%rowtype;
  v_id uuid;
  v_codigo text;
begin
  perform public.suite_exigir_directivo();
  select * into yo from public.suite_usuarios where id = public.suite_usuario_id();
  if p_rol not in ('directivo', 'orientacion', 'docente') then raise exception 'Perfil no válido.'; end if;
  if length(trim(coalesce(p_nombre, ''))) < 5 then raise exception 'Escriba el nombre completo.'; end if;
  if length(trim(coalesce(p_documento, ''))) < 3 then raise exception 'Escriba el número de documento.'; end if;
  if nullif(trim(p_correo), '') is not null and exists (
       select 1 from public.suite_usuarios where colegio_id = yo.colegio_id and tipo = 'personal'
          and lower(correo) = lower(trim(p_correo)) and id is distinct from p_id) then
    raise exception 'Ese correo ya está en otra cuenta del personal.';
  end if;

  if p_id is null then
    if exists (select 1 from public.suite_usuarios
               where colegio_id = yo.colegio_id and tipo = 'personal' and documento = trim(p_documento)) then
      raise exception 'Ya existe una cuenta del personal con ese documento.';
    end if;
    v_codigo := public.suite_generar_codigo();
    insert into public.suite_usuarios (colegio_id, tipo, rol, cargo, documento, nombre, correo, telefono, codigo, codigo_expira, creado_por)
    values (yo.colegio_id, 'personal', p_rol, coalesce(nullif(trim(p_cargo), ''), initcap(p_rol)), trim(p_documento), trim(p_nombre),
            nullif(trim(p_correo), ''), nullif(trim(p_telefono), ''), v_codigo, now() + interval '30 days', yo.nombre)
    returning id into v_id;
  else
    if p_id = yo.id and p_rol <> 'directivo' then
      raise exception 'No puede quitarse a sí mismo el perfil de directivo.';
    end if;
    update public.suite_usuarios
       set nombre = trim(p_nombre), documento = trim(p_documento), rol = p_rol,
           cargo = coalesce(nullif(trim(p_cargo), ''), cargo),
           correo = nullif(trim(p_correo), ''), telefono = nullif(trim(p_telefono), '')
     where id = p_id and colegio_id = yo.colegio_id and tipo = 'personal'
    returning id into v_id;
    if v_id is null then raise exception 'No se encontró la cuenta.'; end if;
  end if;
  return jsonb_build_object('id', v_id, 'codigo', v_codigo);
end $$;

create or replace function public.suite_admin_importar_personal(p_filas jsonb)
returns jsonb language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  f jsonb;
  r jsonb := '[]'::jsonb;
  v_res jsonb;
  v_rol text;
  v_cargo text;
begin
  perform public.suite_exigir_directivo();
  for f in select * from jsonb_array_elements(p_filas) loop
    v_cargo := lower(coalesce(f ->> 'cargo', f ->> 'rol', 'docente'));
    v_rol := case when v_cargo like 'direc%' or v_cargo like 'rect%' or v_cargo like 'coord%' or v_cargo like 'secre%' or v_cargo like 'admin%' then 'directivo'
                  when v_cargo like 'orient%' then 'orientacion' else 'docente' end;
    v_cargo := case when v_cargo like 'rect%' then 'Rector(a)' when v_cargo like 'coord%' then 'Coordinador(a)'
                    when v_cargo like 'secre%' then 'Secretaría' when v_cargo like 'admin%' then 'Administrador(a) del sistema'
                    when v_rol = 'directivo' then 'Directivo(a)' when v_rol = 'orientacion' then 'Orientación' else 'Docente' end;
    begin
      v_res := public.suite_admin_guardar_usuario(null, f ->> 'nombre', f ->> 'documento', v_rol, f ->> 'correo', f ->> 'telefono', v_cargo);
      r := r || jsonb_build_object('nombre', f ->> 'nombre', 'documento', f ->> 'documento', 'rol', v_rol,
                                   'codigo', v_res ->> 'codigo', 'resultado', 'Creada');
    exception when others then
      r := r || jsonb_build_object('nombre', f ->> 'nombre', 'documento', f ->> 'documento', 'rol', v_rol,
                                   'codigo', null, 'resultado', sqlerrm);
    end;
  end loop;
  return r;
end $$;

-- Código nuevo para una cuenta (contraseña olvidada o primera entrega)
create or replace function public.suite_admin_nuevo_codigo(p_id uuid)
returns jsonb language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare v_codigo text := public.suite_generar_codigo(); v_ok uuid;
begin
  perform public.suite_exigir_directivo();
  update public.suite_usuarios
     set codigo = v_codigo, codigo_expira = now() + interval '30 days', intentos = 0, bloqueado_hasta = null
   where id = p_id and colegio_id = (select colegio_id from public.suite_usuarios where id = public.suite_usuario_id())
  returning id into v_ok;
  if v_ok is null then raise exception 'No se encontró la cuenta.'; end if;
  return jsonb_build_object('codigo', v_codigo);
end $$;

create or replace function public.suite_admin_estado_usuario(p_id uuid, p_activo boolean)
returns void language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  perform public.suite_exigir_directivo();
  if p_id = public.suite_usuario_id() and not p_activo then
    raise exception 'No puede desactivar su propia cuenta.';
  end if;
  update public.suite_usuarios set activo = p_activo
   where id = p_id and colegio_id = (select colegio_id from public.suite_usuarios where id = public.suite_usuario_id());
  if not p_activo then delete from public.suite_sesiones where usuario_id = p_id; end if;
end $$;

-- Códigos de familia por estudiante (crea los que falten; opcionalmente regenera uno)
create or replace function public.suite_admin_codigos_familias(p_regenerar text default null)
returns jsonb language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare v_colegio text;
begin
  perform public.suite_exigir_directivo();
  select colegio_id into v_colegio from public.suite_usuarios where id = public.suite_usuario_id();
  if p_regenerar is not null then
    update public.suite_codigos_estudiante
       set codigo = public.suite_generar_codigo(), intentos = 0, bloqueado_hasta = null, created_at = now()
     where colegio_id = v_colegio and documento_estudiante = p_regenerar;
  end if;
  insert into public.suite_codigos_estudiante (colegio_id, documento_estudiante, codigo)
  select v_colegio, e.documento, public.suite_generar_codigo()
    from public.core_estudiantes e
   where e.colegio_id = v_colegio and e.documento is not null
     and coalesce(e.estado, e.estado_matricula, 'Activo') = 'Activo'
  on conflict do nothing;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'documento', e.documento,
      'nombre', coalesce(e.nombre_completo, trim(concat_ws(' ', e.apellidos, e.nombres))),
      'curso', e.curso, 'codigo', c.codigo,
      'acudientes', (select coalesce(jsonb_agg(jsonb_build_object('id', u.id, 'nombre', u.nombre,
                                     'documento', u.documento, 'telefono', u.telefono, 'activo', u.activo)), '[]'::jsonb)
                       from public.suite_familia_estudiantes f join public.suite_usuarios u on u.id = f.usuario_id
                      where f.colegio_id = v_colegio and f.documento_estudiante = e.documento
                        and u.documento not like 'EST-%'))
      order by e.curso, e.nombre_completo)
    from public.core_estudiantes e
    join public.suite_codigos_estudiante c on c.colegio_id = e.colegio_id and c.documento_estudiante = e.documento
   where e.colegio_id = v_colegio and coalesce(e.estado, e.estado_matricula, 'Activo') = 'Activo'), '[]'::jsonb);
end $$;

-- Desvincular un acudiente de un estudiante (por ejemplo, cambio de custodia)
create or replace function public.suite_admin_desvincular(p_usuario uuid, p_documento_estudiante text)
returns void language plpgsql volatile security definer set search_path = public, pg_temp as $$
begin
  perform public.suite_exigir_directivo();
  delete from public.suite_familia_estudiantes
   where usuario_id = p_usuario and documento_estudiante = p_documento_estudiante
     and colegio_id = (select colegio_id from public.suite_usuarios where id = public.suite_usuario_id());
end $$;

-- Instalación: crear (o restablecer) la cuenta de rectoría. Solo desde el SQL Editor.
create or replace function public.suite_crear_rector(p_colegio text, p_documento text, p_nombre text)
returns text language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare v_codigo text := public.suite_generar_codigo();
begin
  insert into public.suite_usuarios (colegio_id, tipo, rol, cargo, documento, nombre, codigo, codigo_expira, creado_por)
  values (p_colegio, 'personal', 'directivo', 'Rector(a)', trim(p_documento), trim(p_nombre), v_codigo, now() + interval '30 days', 'Instalación')
  on conflict (colegio_id, tipo, documento) do update
     set rol = 'directivo', cargo = coalesce(public.suite_usuarios.cargo, 'Rector(a)'), activo = true, codigo = excluded.codigo, codigo_expira = excluded.codigo_expira,
         intentos = 0, bloqueado_hasta = null;
  return 'Código de activación para ' || trim(p_nombre) || ': ' || v_codigo;
end $$;

-- ---------------------------------------------------------------------
-- Acceso de emergencia: si nadie de administración puede entrar
-- ---------------------------------------------------------------------
-- Un directivo genera el código (se muestra UNA sola vez) y lo guarda impreso.
create or replace function public.suite_admin_generar_recuperacion()
returns jsonb language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  yo public.suite_usuarios%rowtype;
  v_codigo text := public.suite_generar_codigo() || '-' || public.suite_generar_codigo();
begin
  perform public.suite_exigir_directivo();
  select * into yo from public.suite_usuarios where id = public.suite_usuario_id();
  insert into public.suite_recuperacion (colegio_id, codigo_hash, creado_por)
  values (yo.colegio_id, crypt(replace(v_codigo, '-', ''), gen_salt('bf', 10)), yo.nombre)
  on conflict (colegio_id) do update
     set codigo_hash = excluded.codigo_hash, creado_por = excluded.creado_por, created_at = now(),
         intentos = 0, bloqueado_hasta = null;
  return jsonb_build_object('codigo', v_codigo);
end $$;

create or replace function public.suite_admin_estado_recuperacion()
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare r public.suite_recuperacion%rowtype;
begin
  perform public.suite_exigir_directivo();
  select * into r from public.suite_recuperacion
   where colegio_id = (select colegio_id from public.suite_usuarios where id = public.suite_usuario_id());
  if not found then return jsonb_build_object('existe', false); end if;
  return jsonb_build_object('existe', true, 'creado_por', r.creado_por, 'created_at', r.created_at);
end $$;

-- Con el código: restablece (o crea) una cuenta de administración y entra. El código se usa una sola vez.
create or replace function public.suite_recuperar_acceso(p_colegio text, p_codigo text, p_documento text, p_nombre text, p_clave text)
returns jsonb language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  r public.suite_recuperacion%rowtype;
  u public.suite_usuarios%rowtype;
begin
  select * into r from public.suite_recuperacion where colegio_id = p_colegio;
  if not found then
    return jsonb_build_object('error', 'Este colegio no tiene un código de emergencia activo. Use el SQL Editor de Supabase (suite_crear_rector).');
  end if;
  if r.bloqueado_hasta is not null and r.bloqueado_hasta > now() then
    return jsonb_build_object('error', 'Demasiados intentos. Espere una hora.');
  end if;
  if r.codigo_hash <> crypt(upper(replace(replace(trim(p_codigo), '-', ''), ' ', '')), r.codigo_hash) then
    update public.suite_recuperacion
       set intentos = intentos + 1,
           bloqueado_hasta = case when intentos + 1 >= 5 then now() + interval '1 hour' end
     where colegio_id = p_colegio;
    return jsonb_build_object('error', 'El código de emergencia no es correcto.');
  end if;
  perform public.suite_validar_clave(p_clave);
  if length(trim(coalesce(p_documento, ''))) < 3 then raise exception 'Escriba su número de documento.'; end if;

  select * into u from public.suite_usuarios where colegio_id = p_colegio and tipo = 'personal' and documento = trim(p_documento);
  if found and u.rol <> 'directivo' then
    raise exception 'Ese documento pertenece a una cuenta que no es de administración. Use el documento de un directivo o uno nuevo.';
  end if;
  if found then
    update public.suite_usuarios
       set clave_hash = crypt(p_clave, gen_salt('bf', 10)), activo = true, intentos = 0, bloqueado_hasta = null,
           codigo = null, codigo_expira = null
     where id = u.id;
  else
    if length(trim(coalesce(p_nombre, ''))) < 5 then raise exception 'Escriba su nombre completo para crear la cuenta.'; end if;
    insert into public.suite_usuarios (colegio_id, tipo, rol, cargo, documento, nombre, clave_hash, creado_por)
    values (p_colegio, 'personal', 'directivo', 'Administrador(a) del sistema', trim(p_documento), trim(p_nombre),
            crypt(p_clave, gen_salt('bf', 10)), 'Acceso de emergencia')
    returning * into u;
  end if;
  delete from public.suite_sesiones where usuario_id = u.id;
  delete from public.suite_recuperacion where colegio_id = p_colegio;   -- un solo uso
  return public.suite_abrir_sesion(u.id);
end $$;

-- ---------------------------------------------------------------------
-- Estudiantes con acceso: el personal crea al estudiante y su contraseña.
-- La familia entra con el DOCUMENTO DEL ESTUDIANTE y esa contraseña.
-- (Cuenta interna "EST-<documento>", vinculada al estudiante.)
-- ---------------------------------------------------------------------
create or replace function public.suite_staff_estudiantes()
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare yo public.suite_usuarios%rowtype;
begin
  select * into yo from public.suite_usuarios where id = public.suite_usuario_id();
  if not found or yo.tipo <> 'personal' then raise exception 'Solo el personal del colegio.'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'documento', e.documento,
      'nombre', coalesce(e.nombre_completo, trim(concat_ws(' ', e.apellidos, e.nombres))),
      'curso', e.curso,
      'verificado', coalesce(e.verificado, true),
      'acceso', a.id is not null and a.activo,
      'acceso_por', a.creado_por,
      'acceso_mio', a.creado_por = yo.nombre,
      'acudientes', (select count(*) from public.suite_familia_estudiantes f join public.suite_usuarios u on u.id = f.usuario_id
                      where f.colegio_id = e.colegio_id and f.documento_estudiante = e.documento and u.documento <> 'EST-' || e.documento))
      order by e.curso, e.nombre_completo)
    from public.core_estudiantes e
    left join public.suite_usuarios a on a.colegio_id = e.colegio_id and a.tipo = 'familia' and a.documento = 'EST-' || e.documento
   where e.colegio_id = yo.colegio_id and coalesce(e.estado, e.estado_matricula, 'Activo') = 'Activo'), '[]'::jsonb);
end $$;

-- Crea (si hace falta) el estudiante y le asigna la contraseña de acceso de su familia
create or replace function public.suite_staff_acceso_estudiante(
  p_documento text, p_clave text, p_acudiente text default null, p_telefono text default null,
  p_correo text default null, p_estudiante jsonb default null)
returns jsonb language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  yo public.suite_usuarios%rowtype;
  acc public.suite_usuarios%rowtype;
  e record;
  v_doc text := trim(coalesce(p_documento, ''));
begin
  select * into yo from public.suite_usuarios where id = public.suite_usuario_id();
  if not found or yo.tipo <> 'personal' then raise exception 'Solo el personal del colegio.'; end if;
  if length(v_doc) < 3 then raise exception 'Escriba el documento del estudiante.'; end if;
  perform public.suite_validar_clave(p_clave);

  -- Estudiante nuevo
  if p_estudiante is not null then
    if exists (select 1 from public.core_estudiantes where colegio_id = yo.colegio_id and documento = v_doc) then
      raise exception 'Ya existe un estudiante con ese documento. Búsquelo en la lista y use "Asignar contraseña".';
    end if;
    if length(trim(coalesce(p_estudiante ->> 'apellidos', ''))) < 2 or length(trim(coalesce(p_estudiante ->> 'nombres', ''))) < 2 then
      raise exception 'Escriba apellidos y nombres del estudiante.';
    end if;
    if length(trim(coalesce(p_estudiante ->> 'curso', ''))) < 1 then raise exception 'Escriba el curso.'; end if;
    insert into public.core_estudiantes (colegio_id, tipo_doc, documento, apellidos, nombres, curso, jornada, estado,
                                         acudiente_nombre, acudiente_tel, verificado, registrado_por)
    values (yo.colegio_id, coalesce(nullif(p_estudiante ->> 'tipo_doc', ''), 'TI'), v_doc,
            upper(trim(p_estudiante ->> 'apellidos')), upper(trim(p_estudiante ->> 'nombres')), trim(p_estudiante ->> 'curso'),
            coalesce(nullif(p_estudiante ->> 'jornada', ''), 'Mañana'), 'Activo',
            nullif(upper(trim(coalesce(p_acudiente, ''))), ''), nullif(trim(coalesce(p_telefono, '')), ''),
            yo.rol = 'directivo', yo.nombre);
  end if;

  select coalesce(nombre_completo, trim(concat_ws(' ', apellidos, nombres))) as nombre,
         coalesce(estado, estado_matricula, 'Activo') as estado, acudiente_nombre
    into e from public.core_estudiantes where colegio_id = yo.colegio_id and documento = v_doc;
  if not found then raise exception 'No existe un estudiante con ese documento.'; end if;
  if e.estado <> 'Activo' then raise exception 'La matrícula de este estudiante no está activa.'; end if;

  select * into acc from public.suite_usuarios where colegio_id = yo.colegio_id and tipo = 'familia' and documento = 'EST-' || v_doc;
  if found then
    if yo.rol <> 'directivo' and acc.creado_por is distinct from yo.nombre then
      raise exception 'Este acceso lo creó otra persona. Solo un directivo puede cambiar su contraseña.';
    end if;
    update public.suite_usuarios
       set clave_hash = crypt(p_clave, gen_salt('bf', 10)), activo = true, intentos = 0, bloqueado_hasta = null,
           telefono = coalesce(nullif(trim(coalesce(p_telefono, '')), ''), telefono),
           correo = coalesce(nullif(lower(trim(coalesce(p_correo, ''))), ''), correo),
           nombre = coalesce(nullif(upper(trim(coalesce(p_acudiente, ''))), ''), nombre)
     where id = acc.id;
    delete from public.suite_sesiones where usuario_id = acc.id;
  else
    insert into public.suite_usuarios (colegio_id, tipo, rol, cargo, documento, nombre, telefono, correo, clave_hash, creado_por)
    values (yo.colegio_id, 'familia', 'acudiente', 'Acudiente', 'EST-' || v_doc,
            coalesce(nullif(upper(trim(coalesce(p_acudiente, ''))), ''), e.acudiente_nombre, 'FAMILIA DE ' || e.nombre),
            nullif(trim(coalesce(p_telefono, '')), ''), nullif(lower(trim(coalesce(p_correo, ''))), ''),
            crypt(p_clave, gen_salt('bf', 10)), yo.nombre)
    returning * into acc;
    insert into public.suite_familia_estudiantes (usuario_id, colegio_id, documento_estudiante)
    values (acc.id, yo.colegio_id, v_doc) on conflict do nothing;
  end if;
  return jsonb_build_object('documento', v_doc, 'nombre', e.nombre);
end $$;

-- ---------------------------------------------------------------------
-- Restablecer la contraseña por correo electrónico
--   La plataforma envía un enlace de un solo uso (vence en 30 minutos).
--   El envío usa Brevo (gratis). Configuración: sección "CORREO" al final.
-- ---------------------------------------------------------------------
create table if not exists public.suite_correo_config (
  colegio_id      text primary key,
  proveedor       text not null default 'brevo',
  api_key         text,
  remitente       text,
  remitente_nombre text,
  url_plataforma  text
);
create table if not exists public.suite_restablecer (
  token_hash text primary key,
  usuario_id uuid not null references public.suite_usuarios (id) on delete cascade,
  expira     timestamptz not null,
  creado     timestamptz not null default now(),
  usado      timestamptz
);
-- Registro de correos enviados (sin el enlace): sirve para revisar envíos
create table if not exists public.suite_correos_enviados (
  id          bigint generated by default as identity primary key,
  colegio_id  text,
  destino     text,
  asunto      text,
  estado      text,
  detalle     text,
  creado      timestamptz not null default now()
);
alter table public.suite_correo_config     enable row level security;
alter table public.suite_restablecer       enable row level security;
alter table public.suite_correos_enviados  enable row level security;
revoke all on public.suite_correo_config, public.suite_restablecer, public.suite_correos_enviados from anon, authenticated;

-- Envío por la API de Brevo usando pg_net (extensión de Supabase). Si no está, solo se registra.
create or replace function public.suite_enviar_correo(p_colegio text, p_destino text, p_nombre text, p_asunto text, p_html text)
returns text language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare c public.suite_correo_config%rowtype;
begin
  select * into c from public.suite_correo_config where colegio_id = p_colegio;
  if not found or coalesce(c.api_key, '') = '' or coalesce(c.remitente, '') = '' then
    insert into public.suite_correos_enviados (colegio_id, destino, asunto, estado, detalle)
    values (p_colegio, p_destino, p_asunto, 'sin_configurar', 'Falta configurar el servicio de correo');
    return 'sin_configurar';
  end if;
  if to_regprocedure('net.http_post(text,jsonb,jsonb,jsonb,integer)') is null then
    insert into public.suite_correos_enviados (colegio_id, destino, asunto, estado, detalle)
    values (p_colegio, p_destino, p_asunto, 'sin_pg_net', 'Active la extensión pg_net en Supabase');
    return 'sin_pg_net';
  end if;
  execute 'select net.http_post(url := $1, body := $2, headers := $3)'
    using 'https://api.brevo.com/v3/smtp/email',
          jsonb_build_object('sender', jsonb_build_object('email', c.remitente, 'name', coalesce(c.remitente_nombre, 'SIGEAD')),
                             'to', jsonb_build_array(jsonb_build_object('email', p_destino, 'name', coalesce(p_nombre, p_destino))),
                             'subject', p_asunto, 'htmlContent', p_html),
          jsonb_build_object('api-key', c.api_key, 'content-type', 'application/json', 'accept', 'application/json');
  insert into public.suite_correos_enviados (colegio_id, destino, asunto, estado)
  values (p_colegio, p_destino, p_asunto, 'enviado');
  return 'enviado';
end $$;

-- Paso 1: la persona escribe su correo o documento. Siempre responde lo mismo (no revela si existe).
create or replace function public.suite_solicitar_restablecer(p_colegio text, p_dato text)
returns jsonb language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare
  u public.suite_usuarios%rowtype;
  c public.suite_correo_config%rowtype;
  v_token text;
  v_url text;
  v_dato text := lower(trim(coalesce(p_dato, '')));
  v_enviados integer := 0;
  v_estado text;
begin
  select * into c from public.suite_correo_config where colegio_id = p_colegio;
  if not found or coalesce(c.api_key, '') = '' then
    return jsonb_build_object('error', 'El colegio aún no tiene activado el envío de correos. Pida un código nuevo en secretaría.');
  end if;
  for u in
    select su.* from public.suite_usuarios su
     where su.colegio_id = p_colegio and su.activo and coalesce(su.correo, '') <> ''
       and (lower(su.correo) = v_dato or su.documento = v_dato
            or su.id in (select f.usuario_id from public.suite_familia_estudiantes f
                          where f.colegio_id = p_colegio and f.documento_estudiante = v_dato))
  loop
    -- máximo 3 solicitudes por hora por cuenta
    continue when (select count(*) from public.suite_restablecer r
                    where r.usuario_id = u.id and r.creado > now() - interval '1 hour') >= 3;
    v_token := encode(gen_random_bytes(24), 'hex');
    insert into public.suite_restablecer (token_hash, usuario_id, expira)
    values (encode(digest(v_token, 'sha256'), 'hex'), u.id, now() + interval '30 minutes');
    v_url := coalesce(nullif(c.url_plataforma, ''), '') || '/index.html?restablecer=' || v_token;
    v_estado := public.suite_enviar_correo(p_colegio, u.correo, u.nombre, 'Restablecer su contraseña de SIGEAD',
      '<div style="font-family:Arial,sans-serif;max-width:520px">' ||
      '<h2 style="color:#10224a">Restablecer contraseña</h2>' ||
      '<p>Hola ' || u.nombre || ', recibimos una solicitud para cambiar su contraseña de la plataforma.</p>' ||
      '<p><a href="' || v_url || '" style="display:inline-block;background:#10224a;color:#fff;padding:12px 18px;border-radius:10px;text-decoration:none;font-weight:bold">Crear una contraseña nueva</a></p>' ||
      '<p style="color:#64748b;font-size:13px">El enlace sirve una sola vez y vence en 30 minutos. Si usted no lo pidió, ignore este correo: su contraseña no cambia.</p></div>');
    v_enviados := v_enviados + 1;
  end loop;
  delete from public.suite_restablecer where expira < now() - interval '1 day';
  return jsonb_build_object('ok', true, 'mensaje',
    'Si el dato corresponde a una cuenta con correo registrado, en unos minutos le llegará un enlace para crear una contraseña nueva. Revise también la carpeta de spam.');
end $$;

-- ¿El enlace sigue vigente? (para mostrar el nombre antes de cambiar la clave)
create or replace function public.suite_revisar_restablecer(p_token text)
returns jsonb language sql stable security definer set search_path = public, extensions, pg_temp as $$
  select coalesce((select jsonb_build_object('nombre', u.nombre, 'tipo', u.tipo)
     from public.suite_restablecer r join public.suite_usuarios u on u.id = r.usuario_id
    where r.token_hash = encode(digest(coalesce(p_token, ''), 'sha256'), 'hex')
      and r.usado is null and r.expira > now() and u.activo),
    jsonb_build_object('error', 'El enlace ya se usó o venció. Pida uno nuevo desde "¿Olvidó su contraseña?".'));
$$;

-- Paso 2: con el enlace, la persona crea la contraseña nueva y entra
create or replace function public.suite_restablecer_clave(p_token text, p_clave text)
returns jsonb language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare r public.suite_restablecer%rowtype;
begin
  select * into r from public.suite_restablecer
   where token_hash = encode(digest(coalesce(p_token, ''), 'sha256'), 'hex') and usado is null and expira > now();
  if not found then
    return jsonb_build_object('error', 'El enlace ya se usó o venció. Pida uno nuevo desde "¿Olvidó su contraseña?".');
  end if;
  perform public.suite_validar_clave(p_clave);
  update public.suite_restablecer set usado = now() where usuario_id = r.usuario_id and usado is null;
  update public.suite_usuarios
     set clave_hash = crypt(p_clave, gen_salt('bf', 10)), intentos = 0, bloqueado_hasta = null, codigo = null, codigo_expira = null
   where id = r.usuario_id;
  delete from public.suite_sesiones where usuario_id = r.usuario_id;
  return public.suite_abrir_sesion(r.usuario_id);
end $$;

-- Cada persona puede registrar o cambiar su correo desde "Mi cuenta"
create or replace function public.suite_actualizar_correo(p_correo text)
returns void language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare u public.suite_usuarios%rowtype; v text := nullif(lower(trim(coalesce(p_correo, ''))), '');
begin
  select * into u from public.suite_usuarios where id = public.suite_usuario_id();
  if not found then raise exception 'Su sesión venció. Vuelva a ingresar.'; end if;
  if v is not null and v !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Escriba un correo válido.'; end if;
  if v is not null and u.tipo = 'personal' and exists (select 1 from public.suite_usuarios
       where colegio_id = u.colegio_id and tipo = 'personal' and lower(correo) = v and id <> u.id) then
    raise exception 'Ese correo ya está en otra cuenta del personal.';
  end if;
  update public.suite_usuarios set correo = v where id = u.id;
end $$;

-- Permisos de ejecución: las funciones internas y de instalación no se exponen
revoke execute on function
  public.suite_crear_rector(text, text, text), public.suite_abrir_sesion(uuid),
  public.suite_datos_usuario(uuid), public.suite_generar_codigo(), public.suite_exigir_directivo(),
  public.suite_validar_clave(text), public.suite_enviar_correo(text, text, text, text, text)
  from public, anon, authenticated;
grant execute on function
  public.suite_usuario_id(), public.suite_rol(), public.suite_es_personal(), public.suite_mis_estudiantes(),
  public.suite_estado(text), public.suite_login(text, text, text, text),
  public.suite_activar(text, text, text, text, text),
  public.suite_familia_verificar(text, text, text),
  public.suite_familia_registrar(text, text, text, text, text, text, text, text, text),
  public.suite_solicitar_restablecer(text, text), public.suite_revisar_restablecer(text),
  public.suite_restablecer_clave(text, text), public.suite_actualizar_correo(text),
  public.suite_staff_estudiantes(), public.suite_staff_acceso_estudiante(text, text, text, text, text, jsonb),
  public.suite_familia_agregar(text, text), public.suite_mi_sesion(), public.suite_cerrar_sesion(),
  public.suite_cambiar_clave(text, text),
  public.suite_admin_usuarios(), public.suite_admin_guardar_usuario(uuid, text, text, text, text, text, text),
  public.suite_admin_generar_recuperacion(), public.suite_admin_estado_recuperacion(),
  public.suite_recuperar_acceso(text, text, text, text, text),
  public.suite_admin_importar_personal(jsonb), public.suite_admin_nuevo_codigo(uuid),
  public.suite_admin_estado_usuario(uuid, boolean), public.suite_admin_codigos_familias(text),
  public.suite_admin_desvincular(uuid, text),
  public.suite_estudiante_familia(text, text)
  to anon, authenticated;
-- Las funciones de sincronización (disparadores) no necesitan permisos de ejecución directa.

-- ---------------------------------------------------------------------
-- 5. SEGURIDAD POR FILAS EN TODAS LAS TABLAS
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  for t in select tablename from pg_tables where schemaname = 'public' and tablename not like 'suite\_%' loop
    execute format('alter table public.%I enable row level security', t);
    -- Limpia políticas anteriores de la suite
    execute format('drop policy if exists suite_personal on public.%I', t);
    execute format('drop policy if exists suite_familias_lectura on public.%I', t);
    execute format('drop policy if exists suite_familias_escritura on public.%I', t);
    execute format('drop policy if exists suite_publico on public.%I', t);
    if t <> 'docentes' then
      execute format(
        'create policy suite_personal on public.%I for all to anon, authenticated
           using ((select public.suite_es_personal())) with check ((select public.suite_es_personal()))', t);
    end if;
  end loop;
end $$;

-- Familias: SOLO la información de sus hijos
create or replace function pg_temp.suite_politica_familia(p_tabla text, p_condicion text)
returns void language plpgsql as $$
begin
  if to_regclass('public.' || p_tabla) is null then return; end if;
  execute format('create policy suite_familias_lectura on public.%I for select to anon, authenticated using (%s)',
                 p_tabla, p_condicion);
end $$;

select pg_temp.suite_politica_familia('core_estudiantes',     'documento in (select public.suite_mis_estudiantes())');
select pg_temp.suite_politica_familia('estudiantes',          'codigo in (select public.suite_mis_estudiantes())');
select pg_temp.suite_politica_familia('notas_calificaciones', 'documento_estudiante in (select public.suite_mis_estudiantes())');
select pg_temp.suite_politica_familia('sigae_asistencia',     'documento_estudiante in (select public.suite_mis_estudiantes())');
select pg_temp.suite_politica_familia('cartera_estudiantes',  'codigo_estudiante in (select public.suite_mis_estudiantes())');
select pg_temp.suite_politica_familia('cartera_facturas',     'codigo_estudiante in (select public.suite_mis_estudiantes())');
select pg_temp.suite_politica_familia('piar_estudiantes',     'documento in (select public.suite_mis_estudiantes())');
select pg_temp.suite_politica_familia('piar_ajustes',         'estudiante_id::text in (select p.id::text from public.piar_estudiantes p where p.documento in (select public.suite_mis_estudiantes()))');
select pg_temp.suite_politica_familia('piar_actas',           'estudiante_id::text in (select p.id::text from public.piar_estudiantes p where p.documento in (select public.suite_mis_estudiantes()))');
select pg_temp.suite_politica_familia('obs_estudiantes',      'doc in (select public.suite_mis_estudiantes())');
select pg_temp.suite_politica_familia('obs_registros',        'student_id in (select o.id from public.obs_estudiantes o where o.doc in (select public.suite_mis_estudiantes()))');
select pg_temp.suite_politica_familia('mensajes_padres',      'codigo_estudiante in (select public.suite_mis_estudiantes())');
-- Información general del colegio que las familias sí pueden ver
select pg_temp.suite_politica_familia('cronograma_actividades', '(select public.suite_rol()) = ''acudiente''');
select pg_temp.suite_politica_familia('comunicados',            '(select public.suite_rol()) = ''acudiente''');
select pg_temp.suite_politica_familia('notas_carga_academica',  '(select public.suite_rol()) = ''acudiente''');
select pg_temp.suite_politica_familia('curriculo_plan_area',    '(select public.suite_rol()) = ''acudiente''');
select pg_temp.suite_politica_familia('obs_directores_grupo',   '(select public.suite_rol()) = ''acudiente''');

-- Familias: lo que pueden escribir
create policy suite_familias_escritura on public.mensajes_padres for insert to anon, authenticated
  with check (codigo_estudiante in (select public.suite_mis_estudiantes()));
create policy suite_familias_escritura on public.piar_actas for all to anon, authenticated
  using (estudiante_id::text in (select p.id::text from public.piar_estudiantes p where p.documento in (select public.suite_mis_estudiantes())))
  with check (estudiante_id::text in (select p.id::text from public.piar_estudiantes p where p.documento in (select public.suite_mis_estudiantes())));
create policy suite_familias_escritura on public.comunicados for update to anon, authenticated
  using ((select public.suite_rol()) = 'acudiente') with check ((select public.suite_rol()) = 'acudiente');

-- Al marcar un comunicado como leído, la familia solo puede cambiar la lista de lecturas
create or replace function public.suite_proteger_comunicado()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_lecturas public.comunicados.lecturas%type;
begin
  if public.suite_rol() = 'acudiente' then
    v_lecturas := new.lecturas;
    new := old;
    new.lecturas := v_lecturas;
  end if;
  return new;
end $$;
drop trigger if exists suite_proteger_comunicado on public.comunicados;
create trigger suite_proteger_comunicado before update on public.comunicados
  for each row execute function public.suite_proteger_comunicado();

-- Público (sin sesión): encuesta de caracterización y evaluaciones con código
create policy suite_publico on public.caracterizacion_estudiantes for insert to anon, authenticated with check (true);
create policy suite_publico on public.evaluaciones for select to anon, authenticated using (coalesce(activa, true));
create policy suite_publico on public.resultados_evaluaciones for insert to anon, authenticated with check (true);

-- La tabla antigua "docentes" guardaba contraseñas en texto plano: queda cerrada.
revoke all on public.docentes from anon, authenticated;

notify pgrst, 'reload schema';

-- =====================================================================
-- 6. CUENTA DE RECTORÍA (instalación) — EDITE Y EJECUTE ESTA LÍNEA
--    Devuelve el código de activación. En la plataforma: "Activar mi cuenta".
-- =====================================================================
-- select public.suite_crear_rector('tomas-carrasquilla-ied', '12345678', 'Nombre del Rector(a)');

-- =====================================================================
-- 7. CORREO PARA RESTABLECER CONTRASEÑAS (Brevo, gratis 300 correos/día)
--    1) Cree cuenta en https://www.brevo.com → verifique el correo remitente
--       (Senders & IP → Senders → Add a sender).
--    2) SMTP & API → API Keys → Generate a new API key.
--    3) En Supabase → Database → Extensions: active "pg_net".
--    4) Edite y ejecute:
-- =====================================================================
-- insert into public.suite_correo_config (colegio_id, api_key, remitente, remitente_nombre, url_plataforma)
-- values ('tomas-carrasquilla-ied', 'xkeysib-...', 'correo.verificado@gmail.com', 'SIGEAD Tomás Carrasquilla',
--         'https://institucioncamilonicolas.nicolasbetancourt444.workers.dev')
-- on conflict (colegio_id) do update set api_key = excluded.api_key, remitente = excluded.remitente,
--   remitente_nombre = excluded.remitente_nombre, url_plataforma = excluded.url_plataforma;

-- =====================================================================
-- REVERTIR (vuelve al acceso con contraseña por perfil)
-- =====================================================================
-- do $$ declare t text; begin
--   for t in select tablename from pg_tables where schemaname = 'public' loop
--     execute format('alter table public.%I disable row level security', t);
--   end loop;
-- end $$;
-- drop function if exists public.suite_estado(text);
-- grant all on public.docentes to anon, authenticated;
