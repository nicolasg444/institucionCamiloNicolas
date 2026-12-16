-- ============================================================================
--  SUITE ESCOLAR · 08 · Una sola contraseña para el estudiante y su acudiente
-- ----------------------------------------------------------------------------
--  Qué hace:
--   · El acudiente entra (perfil "Acudientes") con el DOCUMENTO DEL ESTUDIANTE
--     y la contraseña; el estudiante entra (perfil "Estudiantes") con su mismo
--     documento y LA MISMA contraseña.
--   · Si el colegio asigna o cambia la contraseña de uno, queda igual en el
--     otro (también cuando la cambian desde "Mi cuenta").
--   · Los acudientes que crearon su propia cuenta con su cédula siguen
--     entrando con la suya.
--   · EXCEPCIÓN: si el estudiante y su acudiente ya tenían contraseñas
--     DISTINTAS, quedan "por activar": crean la contraseña única con el
--     código del estudiante (en "Tengo un código de activación").
--
--  Orden: después de 07. Supabase → SQL Editor → pegar todo → Run.
--  Es seguro ejecutarlo varias veces. No borra datos.
-- ============================================================================

create or replace function public.suite_sync_clave_familia()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_doc text; v_tipo text; v_doc_par text; v_id uuid; v_nombre text; v_estado text; v_acud text; par public.suite_usuarios%rowtype;
begin
  if new.clave_hash is null then return new; end if;
  if new.tipo = 'estudiante' then
    v_doc := new.documento; v_tipo := 'familia'; v_doc_par := 'EST-' || new.documento;
  elsif new.tipo = 'familia' and new.documento like 'EST-%' then
    v_doc := substr(new.documento, 5); v_tipo := 'estudiante'; v_doc_par := v_doc;
  else
    return new;
  end if;

  select * into par from public.suite_usuarios where colegio_id = new.colegio_id and tipo = v_tipo and documento = v_doc_par;
  if found then
    if par.clave_hash is distinct from new.clave_hash then
      update public.suite_usuarios set clave_hash = new.clave_hash, activo = true, intentos = 0, bloqueado_hasta = null where id = par.id;
      delete from public.suite_sesiones where usuario_id = par.id;
    end if;
    return new;
  end if;

  -- Crea la cuenta que falta (con la misma contraseña) si el estudiante está matriculado
  select coalesce(e.nombre_completo, trim(concat_ws(' ', e.apellidos, e.nombres))), coalesce(e.estado, e.estado_matricula, 'Activo'),
         e.acudiente_nombre
    into v_nombre, v_estado, v_acud
    from public.core_estudiantes e where e.colegio_id = new.colegio_id and e.documento = v_doc;
  if not found or v_estado <> 'Activo' then return new; end if;
  insert into public.suite_usuarios (colegio_id, tipo, rol, cargo, documento, nombre, clave_hash, creado_por)
  values (new.colegio_id, v_tipo, case when v_tipo = 'familia' then 'acudiente' else 'estudiante' end,
          case when v_tipo = 'familia' then 'Acudiente' else 'Estudiante' end, v_doc_par,
          case when v_tipo = 'familia' then coalesce(nullif(upper(trim(coalesce(v_acud, ''))), ''), 'FAMILIA DE ' || v_nombre) else v_nombre end,
          new.clave_hash, new.creado_por)
  on conflict (colegio_id, tipo, documento) do nothing
  returning id into v_id;
  if v_id is not null then
    insert into public.suite_familia_estudiantes (usuario_id, colegio_id, documento_estudiante)
    values (v_id, new.colegio_id, v_doc) on conflict do nothing;
  end if;
  return new;
end $$;

drop trigger if exists suite_sync_clave_familia on public.suite_usuarios;
create trigger suite_sync_clave_familia after insert or update of clave_hash on public.suite_usuarios
  for each row execute function public.suite_sync_clave_familia();

-- ---------------------------------------------------------------------------
-- EXCEPCIÓN: estudiante y acudiente que YA tenían contraseñas distintas.
-- No se elige una por ellos: ambas cuentas quedan "por activar" y la familia
-- (o el estudiante) crea la contraseña única con el CÓDIGO DEL ESTUDIANTE
-- que entrega el colegio (el mismo de "Soy familia nueva").
-- ---------------------------------------------------------------------------
alter table public.suite_usuarios add column if not exists activar_clave_unica boolean not null default false;

do $$
declare r record;
begin
  for r in
    select f.id as fam, s.id as est, f.colegio_id, s.documento
      from public.suite_usuarios f
      join public.suite_usuarios s on s.colegio_id = f.colegio_id and s.tipo = 'estudiante' and f.documento = 'EST-' || s.documento
     where f.tipo = 'familia' and f.clave_hash is not null and s.clave_hash is not null and f.clave_hash <> s.clave_hash
  loop
    update public.suite_usuarios set clave_hash = null, activar_clave_unica = true where id in (r.fam, r.est);
    delete from public.suite_sesiones where usuario_id in (r.fam, r.est);
    -- Que exista el código del estudiante para activar
    insert into public.suite_codigos_estudiante (colegio_id, documento_estudiante, codigo)
    values (r.colegio_id, r.documento, public.suite_generar_codigo())
    on conflict (colegio_id, documento_estudiante) do nothing;
  end loop;
end $$;

-- Igualar las demás cuentas (sin conflicto): la que tiene contraseña se la pasa a la otra
update public.suite_usuarios set clave_hash = clave_hash
 where tipo = 'familia' and documento like 'EST-%' and clave_hash is not null;
update public.suite_usuarios u set clave_hash = u.clave_hash
 where u.tipo = 'estudiante' and u.clave_hash is not null
   and not exists (select 1 from public.suite_usuarios f where f.colegio_id = u.colegio_id and f.tipo = 'familia' and f.documento = 'EST-' || u.documento);

-- ¿Este documento de estudiante debe activar su contraseña única con código?
create or replace function public.suite_estado_acceso(p_colegio text, p_documento text)
returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object('activar', exists (
    select 1 from public.suite_usuarios u
     where u.colegio_id = p_colegio and u.activar_clave_unica and u.clave_hash is null
       and ((u.tipo = 'estudiante' and u.documento = trim(p_documento)) or (u.tipo = 'familia' and u.documento = 'EST-' || trim(p_documento)))));
$$;

-- Activar la contraseña única con el código del estudiante (sirve para estudiante y acudiente)
create or replace function public.suite_activar_clave_unica(p_colegio text, p_documento text, p_codigo text, p_clave text, p_perfil text)
returns jsonb language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare v_doc text := trim(coalesce(p_documento, '')); c public.suite_codigos_estudiante%rowtype; fam public.suite_usuarios%rowtype; v_id uuid;
begin
  perform public.suite_validar_clave(p_clave);
  select * into c from public.suite_codigos_estudiante where colegio_id = p_colegio and documento_estudiante = v_doc;
  if found and c.bloqueado_hasta is not null and c.bloqueado_hasta > now() then
    raise exception 'Demasiados intentos. Espere 30 minutos o solicite ayuda en secretaría.';
  end if;
  if not found or c.codigo <> upper(replace(trim(coalesce(p_codigo, '')), '-', '')) then
    if found then
      update public.suite_codigos_estudiante set intentos = intentos + 1,
             bloqueado_hasta = case when intentos + 1 >= 8 then now() + interval '30 minutes' end
       where colegio_id = c.colegio_id and documento_estudiante = c.documento_estudiante;
    end if;
    return jsonb_build_object('error', 'El documento o el código de activación no coinciden. Pida el código del estudiante en el colegio.');
  end if;
  select * into fam from public.suite_usuarios where colegio_id = p_colegio and tipo = 'familia' and documento = 'EST-' || v_doc;
  if not found then raise exception 'Este estudiante aún no tiene acceso. Pídalo en el colegio.'; end if;
  update public.suite_codigos_estudiante set intentos = 0, bloqueado_hasta = null where colegio_id = c.colegio_id and documento_estudiante = v_doc;
  -- Se guarda en la familia y el disparador la copia al estudiante
  update public.suite_usuarios set clave_hash = crypt(p_clave, gen_salt('bf', 10)), activar_clave_unica = false, activo = true,
         intentos = 0, bloqueado_hasta = null where id = fam.id;
  update public.suite_usuarios set activar_clave_unica = false
   where colegio_id = p_colegio and tipo = 'estudiante' and documento = v_doc;
  select id into v_id from public.suite_usuarios
   where colegio_id = p_colegio and ((p_perfil = 'estudiante' and tipo = 'estudiante' and documento = v_doc)
                                  or (p_perfil <> 'estudiante' and tipo = 'familia' and documento = 'EST-' || v_doc));
  return public.suite_abrir_sesion(coalesce(v_id, fam.id)) || jsonb_build_object('estudiante_actual', v_doc);
end $$;

-- El ingreso del estudiante avisa que debe activar con código
create or replace function public.suite_login_estudiante(p_colegio text, p_documento text, p_clave text)
returns jsonb language plpgsql volatile security definer set search_path = public, extensions, pg_temp as $$
declare u public.suite_usuarios%rowtype; v_doc text := trim(coalesce(p_documento, '')); v_estado text;
begin
  select * into u from public.suite_usuarios where colegio_id = p_colegio and tipo = 'estudiante' and documento = v_doc;
  if not found then
    return jsonb_build_object('error', 'Documento o contraseña incorrectos. Si aún no tiene contraseña, pídala a su director(a) de grupo.');
  end if;
  if u.activar_clave_unica and u.clave_hash is null then
    return jsonb_build_object('error', 'Su acceso debe activarse con el código de activación (el código del estudiante que entrega el colegio). Use "Tengo un código de activación".', 'activar', true);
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

-- Cuando el colegio asigna una contraseña nueva, ya no hace falta activar
create or replace function public.suite_limpiar_activacion()
returns trigger language plpgsql as $$
begin
  if new.clave_hash is not null and new.activar_clave_unica then new.activar_clave_unica := false; end if;
  return new;
end $$;
drop trigger if exists suite_limpiar_activacion on public.suite_usuarios;
create trigger suite_limpiar_activacion before update of clave_hash on public.suite_usuarios
  for each row execute function public.suite_limpiar_activacion();

grant execute on function public.suite_estado_acceso(text, text) to anon, authenticated;
grant execute on function public.suite_activar_clave_unica(text, text, text, text, text) to anon, authenticated;

notify pgrst, 'reload schema';
