-- =========================================================
--  v46 · El descuento con código también respeta el máximo (Datos del negocio › Descuento máximo)
--  Don Roberto: en la venta el descuento va en % y hasta 10 %, con el código de autorización.
-- =========================================================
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
  v_pct := coalesce((select descuento_max from public.config_ventas where id = 1), 10);
  v_lim := round((v_min + 0.01) * (1 - v_pct / 100), 2) - 0.01;

  -- ya autorizado en esta venta (al volver a guardarla)
  if p_pedido is not null then
    select (desc_autorizado ->> p_producto::text)::numeric into v_aut from public.pedidos where id = p_pedido;
    if v_aut is not null and p_precio >= v_aut - 0.01 then return; end if;
  end if;
  -- con el código de autorización: hasta el máximo %
  if public.autorizacion_vigente('descuento') then
    if p_precio < v_lim then
      raise exception '% no se puede bajar más de % %% (mínimo ₡%). Pídale al administrador.',
        p_desc, trim(trailing '.' from to_char(v_pct, 'FM990.99')), trim(trailing '.' from to_char(v_lim + 0.01, 'FM999999999990.99'))
        using errcode = '42501';
    end if;
    return;
  end if;
  if public.pide_autorizacion('descuento') then
    raise exception 'Para bajar el precio de % hace falta el código de autorización.', p_desc using errcode = '42501';
  end if;
  if not public.puede('precios') then
    if p_precio < v_min then
      raise exception 'No tiene permiso para bajar precios: % va a ₡%.', p_desc, trim(trailing '.' from to_char(v_min + 0.01, 'FM999999999990.99'))
        using errcode = '42501';
    end if;
    return;
  end if;
  if p_precio < v_lim then
    raise exception '% no se puede bajar más de % %% (mínimo ₡%). Pídale al administrador.',
      p_desc, trim(trailing '.' from to_char(v_pct, 'FM990.99')), trim(trailing '.' from to_char(v_lim + 0.01, 'FM999999999990.99'))
      using errcode = '42501';
  end if;
end $$;

-- lo que pidió don Roberto: máximo 10 % (el administrador lo cambia en Datos del negocio)
update public.config_ventas set descuento_max = 10, cambiado_at = now() where id = 1;
