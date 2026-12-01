-- =====================================================================
-- ALMACÉN LA CAMPIÑA · v36 · COMPU SERVIDOR (COPIA LOCAL)
-- Corra este archivo DESPUÉS de v35. Se puede correr las veces que quiera.
--
-- Una compu del almacén (con el programa de escritorio) guarda en una
-- carpeta suya una copia de todo: comprobantes electrónicos (XML, respuesta
-- de Hacienda y PDF), facturas de proveedores, la base completa y las fotos.
-- Sirve si algún día fallan la base de datos y la nube.
--
-- - Solo el administrador autoriza una compu (Datos del negocio → Compu
--   servidor). Al autorizarla se le da una llave larga que queda guardada
--   cifrada en esa compu; en la base solo queda su huella (sha-256).
-- - La compu baja la copia con esa llave aunque quien esté usando el panel
--   sea un empleado: la copia no depende de la sesión de nadie.
-- - Quitar la autorización corta la copia al instante.
-- - Autorizar y quitar quedan en la bitácora.
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;

do $$
begin
  if to_regprocedure('public.es_administrador()') is null then
    raise exception 'Primero corra v16 y v17.';
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 1. Las compus autorizadas
-- ---------------------------------------------------------------------
create table if not exists public.copia_equipos (
  id               bigint generated always as identity primary key,
  nombre           text not null check (char_length(btrim(nombre)) between 2 and 60),
  llave_huella     text not null unique,
  activo           boolean not null default true,
  creado_por       uuid,
  creado_at        timestamptz not null default now(),
  quitado_at       timestamptz,
  ultimo_contacto  timestamptz,
  ultimo_estado    text check (ultimo_estado is null or char_length(ultimo_estado) <= 300)
);
alter table public.copia_equipos enable row level security;
revoke all on public.copia_equipos from anon, authenticated;

do $$
begin
  if to_regprocedure('public.registrar_auditoria()') is not null then
    drop trigger if exists trg_auditoria on public.copia_equipos;
    create trigger trg_auditoria after insert or update or delete on public.copia_equipos
      for each row execute function public.registrar_auditoria();
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 2. El administrador autoriza una compu: devuelve la llave UNA sola vez
-- ---------------------------------------------------------------------
create or replace function public.copia_autorizar(p_nombre text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_llave text; v_id bigint; v_nombre text := btrim(coalesce(p_nombre, ''));
begin
  if not public.es_administrador() then
    raise exception 'Solo el administrador (con el código del celular) autoriza la compu servidor.' using errcode = '42501';
  end if;
  if char_length(v_nombre) < 2 or char_length(v_nombre) > 60 then
    raise exception 'Escriba un nombre para la compu (2 a 60 letras).' using errcode = 'P0001';
  end if;
  if (select count(*) from public.copia_equipos where activo) >= 5 then
    raise exception 'Ya hay 5 compus autorizadas: quite alguna primero.' using errcode = 'P0001';
  end if;
  v_llave := encode(extensions.gen_random_bytes(32), 'hex');
  insert into public.copia_equipos (nombre, llave_huella, creado_por)
  values (v_nombre, encode(extensions.digest(v_llave, 'sha256'), 'hex'), auth.uid())
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'llave', v_llave);
end $$;
revoke all on function public.copia_autorizar(text) from public, anon;
grant execute on function public.copia_autorizar(text) to authenticated;

create or replace function public.copia_quitar(p_id bigint)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.es_administrador() then
    raise exception 'Solo el administrador quita la compu servidor.' using errcode = '42501';
  end if;
  update public.copia_equipos set activo = false, quitado_at = now() where id = p_id and activo;
end $$;
revoke all on function public.copia_quitar(bigint) from public, anon;
grant execute on function public.copia_quitar(bigint) to authenticated;

create or replace function public.copia_equipos_panel()
returns table (id bigint, nombre text, activo boolean, creado_at timestamptz, ultimo_contacto timestamptz, ultimo_estado text)
language sql stable security definer set search_path = '' as $$
  select e.id, e.nombre, e.activo, e.creado_at, e.ultimo_contacto, e.ultimo_estado
    from public.copia_equipos e
   where public.es_administrador() and (e.activo or e.quitado_at > now() - interval '30 days')
   order by e.activo desc, e.id desc;
$$;
revoke all on function public.copia_equipos_panel() from public, anon;
grant execute on function public.copia_equipos_panel() to authenticated;

-- ---------------------------------------------------------------------
-- 3. Para la función "copia" (llave de servicio): la lista de archivos de un bucket
--    (la API de archivos no lista carpetas enteras de una vez)
-- ---------------------------------------------------------------------
create or replace function public.copia_lista_archivos(p_bucket text, p_desde int, p_cuantos int)
returns table (nombre text, bytes bigint, cambiado timestamptz)
language sql stable security definer set search_path = '' as $$
  select o.name, coalesce((o.metadata ->> 'size')::bigint, 0), coalesce(o.updated_at, o.created_at)
    from storage.objects o
   where o.bucket_id = p_bucket and p_bucket in ('productos', 'comprobantes')
   order by o.name
  offset greatest(coalesce(p_desde, 0), 0) limit least(greatest(coalesce(p_cuantos, 500), 1), 1000);
$$;
revoke all on function public.copia_lista_archivos(text, int, int) from public, anon, authenticated;
grant execute on function public.copia_lista_archivos(text, int, int) to service_role;
