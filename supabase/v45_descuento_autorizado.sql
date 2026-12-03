-- =========================================================
--  v45 · Código de autorización del almacén y descuentos autorizados
--  - Un solo código del almacén, siempre el mismo: el administrador lo ve (y lo cambia cuando
--    quiera) en Datos del negocio. Sirve para todo lo que pide autorización (notas de crédito,
--    crédito, estados de cuenta, descuentos). El código personal de alguien con "Autoriza" también sirve.
--  - Descuentos: si el administrador lo pide, en la venta nadie (menos el administrador) baja un
--    precio sin el código. Con él se puede bajar hasta el costo; el permiso dura 30 minutos en esa
--    sesión y la rebaja queda anotada en la venta (se puede volver a guardar sin pedirlo otra vez).
-- =========================================================

-- el código del almacén (lo ve solo el administrador)
create table if not exists public.codigo_autorizacion (
  id          smallint primary key default 1 check (id = 1),
  codigo      text not null check (codigo ~ '^[0-9]{4,6}$'),
  cambiado_at timestamptz not null default now()
);
alter table public.codigo_autorizacion enable row level security;
insert into public.codigo_autorizacion (id, codigo)
values (1, lpad((floor(random() * 900000) + 100000)::int::text, 6, '0')) on conflict do nothing;

create or replace function public.codigo_autorizacion_ver()
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if not public.es_administrador() then raise exception 'Solo el administrador ve el código.' using errcode = '42501'; end if;
  return (select jsonb_build_object('codigo', codigo, 'cambiado_at', cambiado_at) from public.codigo_autorizacion where id = 1);
end $$;

create or replace function public.codigo_autorizacion_poner(p_codigo text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v text := nullif(btrim(coalesce(p_codigo, '')), '');
begin
  if not public.es_administrador() then raise exception 'Solo el administrador cambia el código.' using errcode = '42501'; end if;
  if v is null then v := lpad((floor(random() * 900000) + 100000)::int::text, 6, '0'); end if;   -- vacío: uno nuevo al azar
  if v !~ '^[0-9]{4,6}$' then raise exception 'El código son de 4 a 6 números.'; end if;
  if v ~ '^(\d)\1+$' or '0123456789' like '%' || v || '%' or '9876543210' like '%' || v || '%' then
    raise exception 'Ese código es muy fácil de adivinar (1111, 1234…). Use otro.';
  end if;
  update public.codigo_autorizacion set codigo = v, cambiado_at = now() where id = 1;
  insert into public.auditoria (user_id, quien, tabla, accion, registro, etiqueta, cambios, origen)
  select auth.uid(), coalesce(nullif(a.nombre, ''), 'Administrador'), 'codigo_autorizacion', 'UPDATE', '1', 'Código de autorización',
         '{"codigo": ["(oculto)", "(oculto)"]}'::jsonb, 'código de autorización'
    from public.admins a where a.user_id = auth.uid();
  return jsonb_build_object('codigo', v);
end $$;

-- copia para revisar sin internet: también el código del almacén (solo su huella, no el número)
create or replace function public.personal_local()
returns jsonb language sql stable security definer set search_path = '' as $$
  select case when public.es_personal() then jsonb_build_object(
    'sal', (select sal from public.personal_conf where id = 1),
    'codigo_aut', (select public.hash_pin(c.codigo, p.sal) from public.codigo_autorizacion c, public.personal_conf p where c.id = 1 and p.id = 1),
    'lista', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'nombre', nombre, 'pin', pin, 'vende', vende, 'cobra', cobra, 'autoriza', autoriza)
                       order by nombre) from public.personal where activo), '[]'::jsonb)) end;
$$;

-- permisos de autorización vigentes (por usuario del panel)
create table if not exists public.autorizaciones_vigentes (
  user_id uuid not null,
  que     text not null,
  persona text,
  hasta   timestamptz not null,
  primary key (user_id, que)
);
alter table public.autorizaciones_vigentes enable row level security;

create or replace function public.autorizacion_vigente(p_que text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.autorizaciones_vigentes where user_id = auth.uid() and que = p_que and hasta > now());
$$;

create or replace function public.pide_autorizacion(p_que text)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(p_que = any (string_to_array((select valor from public.ajustes where clave = 'autorizar'), ',')), false);
$$;

-- lo más bajo que se autorizó por producto en esta venta: { "<producto_id>": precio }
alter table public.pedidos add column if not exists desc_autorizado jsonb;

-- (v43 + v45) quién atendió y las rebajas autorizadas solo los cambia el sistema
create or replace function public.proteger_atendio()
returns trigger language plpgsql set search_path = '' as $$
begin
  if coalesce(current_setting('lc.atendio', true), '') <> 'si' then
    if tg_op = 'INSERT' then
      new.vendedor_id := null; new.vendedor := null; new.cajero_id := null; new.cajero := null; new.en_caja := false;
    else
      new.vendedor_id := old.vendedor_id; new.vendedor := old.vendedor;
      new.cajero_id := old.cajero_id; new.cajero := old.cajero; new.en_caja := old.en_caja;
    end if;
  end if;
  if coalesce(current_setting('lc.desc_aut', true), '') <> 'si' then
    new.desc_autorizado := case when tg_op = 'INSERT' then null else old.desc_autorizado end;
  end if;
  if new.en_caja and new.estado <> 'abierta' then new.en_caja := false; end if;
  return new;
end $$;

-- autorizar: ahora también descuentos (deja el permiso vigente 30 minutos)
create or replace function public.autorizar(p_codigo text, p_que text, p_detalle text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb; v_quien text;
begin
  if p_que not in ('nc', 'credito', 'estado_cuenta', 'descuento') then raise exception 'No se sabe qué autorizar.'; end if;
  if not public.es_personal() then raise exception 'Sin permiso.' using errcode = '42501'; end if;
  -- el código del almacén (con el mismo control de intentos malos que los códigos personales)
  if exists (select 1 from public.codigo_autorizacion where id = 1 and codigo = coalesce(p_codigo, ''))
     and not exists (select 1 from public.personal_intentos where user_id = auth.uid() and bloqueo_hasta > now()) then
    update public.personal_intentos set fallos = 0, bloqueo_hasta = null where user_id = auth.uid();
    r := jsonb_build_object('ok', true, 'id', null, 'nombre', 'código del almacén', 'autoriza', true);
  else
    r := public.personal_quien(p_codigo, 'autoriza');
    if not coalesce((r ->> 'ok')::boolean, false) then return r; end if;
  end if;
  select coalesce(nullif(a.nombre, ''), 'Usuario') into v_quien from public.admins a where a.user_id = auth.uid();
  insert into public.auditoria (user_id, quien, tabla, accion, registro, etiqueta, cambios, origen, motivo)
  values (auth.uid(), coalesce(v_quien, 'Usuario'), 'autorizaciones', 'INSERT', coalesce(r ->> 'id', 'almacen'), left(nullif(btrim(coalesce(p_detalle, '')), ''), 120),
          jsonb_build_object('autorizo', r ->> 'nombre', 'que', p_que), 'autorización', null);
  if p_que = 'descuento' then
    insert into public.autorizaciones_vigentes (user_id, que, persona, hasta) values (auth.uid(), 'descuento', r ->> 'nombre', now() + interval '30 minutes')
    on conflict (user_id, que) do update set persona = excluded.persona, hasta = excluded.hasta;
  end if;
  return r;
end $$;

-- el precio de un renglón de venta o proforma
create or replace function public.revisar_precio_venta(p_producto bigint, p_pedido bigint, p_precio numeric, p_desc text)
returns void language plpgsql stable security definer set search_path = '' as $$
declare v_min numeric; v_lim numeric; v_pct numeric; v_costo numeric; v_aut numeric;
begin
  if p_producto is null or public.es_administrador() then return; end if;   -- el panel le pide confirmar al administrador

  v_min := public.precio_minimo_venta(p_producto, p_pedido);   -- precio que le toca (ya con un céntimo de holgura)
  if v_min is not null and p_precio >= v_min then return; end if;   -- a su precio normal (o más) siempre se vende

  -- al bajarlo, nunca por debajo del costo (con la exoneración, el costo baja igual que el precio)
  select costo into v_costo from public.productos where id = p_producto;
  if v_costo is not null and v_costo > 0 then
    v_costo := round(v_costo * public.factor_exoneracion(p_producto, p_pedido), 2);
    if p_precio < v_costo - 0.01 then
      raise exception '% no se puede vender por debajo del costo (₡%). Pídale al administrador.',
        p_desc, trim(trailing '.' from to_char(v_costo, 'FM999999999990.99')) using errcode = '42501';
    end if;
  end if;
  if v_min is null then return; end if;                         -- producto "a consultar": lo pone quien vende

  -- v45: con el código de quien autoriza (vigente) o ya autorizado en esta venta, hasta el costo
  if public.autorizacion_vigente('descuento') then return; end if;
  if p_pedido is not null then
    select (desc_autorizado ->> p_producto::text)::numeric into v_aut from public.pedidos where id = p_pedido;
    if v_aut is not null and p_precio >= v_aut - 0.01 then return; end if;
  end if;
  if public.pide_autorizacion('descuento') then
    raise exception 'Para bajar el precio de % hace falta el código de quien autoriza.', p_desc using errcode = '42501';
  end if;

  if not public.puede('precios') then
    if p_precio < v_min then
      raise exception 'No tiene permiso para bajar precios: % va a ₡%.', p_desc, trim(trailing '.' from to_char(v_min + 0.01, 'FM999999999990.99'))
        using errcode = '42501';
    end if;
    return;
  end if;

  v_pct := coalesce((select descuento_max from public.config_ventas where id = 1), 15);
  v_lim := round((v_min + 0.01) * (1 - v_pct / 100), 2) - 0.01;
  if p_precio < v_lim then
    raise exception '% no se puede bajar más de % %% (mínimo ₡%). Pídale al administrador.',
      p_desc, trim(trailing '.' from to_char(v_pct, 'FM990.99')), trim(trailing '.' from to_char(v_lim + 0.01, 'FM999999999990.99'))
      using errcode = '42501';
  end if;
end $$;

-- el renglón pasa la revisión; si fue con el código, la rebaja queda anotada en la venta
create or replace function public.permiso_precio_venta()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_min numeric; v_aut numeric;
begin
  if auth.uid() is null or new.producto_id is null then return new; end if;
  if tg_op = 'UPDATE' and new.precio_unit is not distinct from old.precio_unit
     and new.producto_id is not distinct from old.producto_id then return new; end if;
  perform public.revisar_precio_venta(new.producto_id, new.pedido_id, new.precio_unit, new.descripcion);
  if new.pedido_id is not null and not public.es_administrador() and public.autorizacion_vigente('descuento') then
    v_min := public.precio_minimo_venta(new.producto_id, new.pedido_id);
    if v_min is not null and new.precio_unit < v_min then
      select (desc_autorizado ->> new.producto_id::text)::numeric into v_aut from public.pedidos where id = new.pedido_id;
      perform set_config('lc.desc_aut', 'si', true);
      perform set_config('lc.bitacora_origen', 'descuento autorizado', true);
      update public.pedidos
         set desc_autorizado = coalesce(desc_autorizado, '{}'::jsonb) || jsonb_build_object(new.producto_id::text, least(new.precio_unit, coalesce(v_aut, new.precio_unit)))
       where id = new.pedido_id;
      perform set_config('lc.desc_aut', '', true);
      perform set_config('lc.bitacora_origen', '', true);
    end if;
  end if;
  return new;
end $$;

-- ajustes: "descuento" entre lo que se puede pedir autorizar
alter table public.ajustes drop constraint if exists ajuste_v43;
alter table public.ajustes add constraint ajuste_v43 check (
  (clave <> 'codigo_personal' or valor in ('si', 'no'))
  and (clave <> 'autorizar' or valor ~ '^((nc|credito|estado_cuenta|descuento)(,(nc|credito|estado_cuenta|descuento))*)?$'));

revoke all on function public.codigo_autorizacion_ver() from public, anon;
revoke all on function public.codigo_autorizacion_poner(text) from public, anon;
grant execute on function public.codigo_autorizacion_ver() to authenticated;
grant execute on function public.codigo_autorizacion_poner(text) to authenticated;
revoke all on function public.autorizacion_vigente(text) from public, anon;
revoke all on function public.pide_autorizacion(text) from public, anon;
grant execute on function public.autorizacion_vigente(text) to authenticated;
grant execute on function public.pide_autorizacion(text) to authenticated;
