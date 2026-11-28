-- =====================================================================
-- ALMACÉN LA CAMPIÑA · v31 · PROFORMAS Y GANANCIA
-- Corra este archivo DESPUÉS de v28_margen_precios.sql (y de v29/v30 si
-- los tiene). Se puede correr las veces que quiera. Si algún día vuelve a
-- correr v17, v24 o v28, corra otra vez este al final.
--
-- 1. Proformas (cotizaciones): se arman igual que una venta, no rebajan
--    inventario ni cobran. Se imprimen o se mandan por WhatsApp y, si el
--    cliente acepta, se pasan a venta con un botón.
-- 2. Ganancia: cada renglón de venta guarda el costo que tenía el producto
--    ese día (pedido_items.costo_unit) y Reportes → Ganancia muestra cuánto
--    se ganó por venta, por producto y por categoría.
-- 3. Al bajar un precio, nadie (salvo el administrador) lo deja por debajo
--    del costo. A su precio normal siempre se puede vender.
-- 4. Costos desde Excel: poner_costos() (Productos → Importar de Excel con
--    una columna "Costo").
--
-- El costo de un producto es lo que le cuesta a usted cada unidad, CON IVA
-- (como lo pone la entrada de mercadería).
-- =====================================================================

do $$
begin
  if to_regclass('public.config_ventas') is null then
    raise exception 'Primero corra v28_margen_precios.sql.';
  end if;
  if to_regclass('public.devolucion_items') is null then
    raise exception 'Primero corra v23_devoluciones.sql.';
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 0. Tarifa de IVA (%) de un código de Hacienda
-- ---------------------------------------------------------------------
create or replace function public.tarifa_iva(p_codigo text)
returns numeric language sql immutable set search_path = '' as $$
  select case coalesce(p_codigo, '08') when '02' then 1 when '03' then 2 when '04' then 4 when '06' then 4
                                       when '07' then 8 when '08' then 13 when '09' then 0.5 else 0 end::numeric;
$$;
grant execute on function public.tarifa_iva(text) to authenticated;

-- cuánto baja el precio por la exoneración de esa venta (1 = nada)
create or replace function public.factor_exoneracion(p_producto bigint, p_pedido bigint)
returns numeric language plpgsql stable security definer set search_path = '' as $$
declare v_exo jsonb; pr record; t numeric; pts numeric;
begin
  if p_pedido is null then return 1; end if;
  select exoneracion into v_exo from public.pedidos where id = p_pedido;
  if jsonb_typeof(v_exo) is distinct from 'object' then return 1; end if;
  select cabys, iva_codigo into pr from public.productos where id = p_producto;
  if jsonb_typeof(v_exo->'cabys') = 'array' and jsonb_array_length(v_exo->'cabys') > 0
     and (pr.cabys is null or not (v_exo->'cabys') ? pr.cabys) then return 1; end if;
  t := public.tarifa_iva(pr.iva_codigo);
  pts := least(coalesce((v_exo->>'porcentaje')::numeric, 0), t);
  if t > 0 and pts > 0 then return (1 + (t - pts) / 100) / (1 + t / 100); end if;
  return 1;
end $$;
revoke all on function public.factor_exoneracion(bigint, bigint) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 1. La regla del precio (venta y proforma), ahora también con el costo
-- ---------------------------------------------------------------------
create or replace function public.revisar_precio_venta(p_producto bigint, p_pedido bigint, p_precio numeric, p_desc text)
returns void language plpgsql stable security definer set search_path = '' as $$
declare v_min numeric; v_lim numeric; v_pct numeric; v_costo numeric;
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
revoke all on function public.revisar_precio_venta(bigint, bigint, numeric, text) from public, anon, authenticated;

-- el disparador de cada renglón de venta: la misma regla.
-- (security definer: antes, un usuario que editaba una venta ya guardada no
--  podía usar precio_minimo_venta y le salía "permission denied")
create or replace function public.permiso_precio_venta()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or new.producto_id is null then return new; end if;
  if tg_op = 'UPDATE' and new.precio_unit is not distinct from old.precio_unit
     and new.producto_id is not distinct from old.producto_id then return new; end if;
  perform public.revisar_precio_venta(new.producto_id, new.pedido_id, new.precio_unit, new.descripcion);
  return new;
end $$;
revoke all on function public.permiso_precio_venta() from public, anon, authenticated;

drop trigger if exists trg_permiso_precio_venta on public.pedido_items;
create trigger trg_permiso_precio_venta before insert or update on public.pedido_items
  for each row execute function public.permiso_precio_venta();

-- ---------------------------------------------------------------------
-- 2. El costo de cada renglón de venta (foto del día en que se vendió)
-- ---------------------------------------------------------------------
alter table public.pedido_items add column if not exists costo_unit numeric(14,2);

create or replace function public.costo_renglon()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' or new.producto_id is distinct from old.producto_id then
    new.costo_unit := case when new.producto_id is null then null
                           else (select costo from public.productos where id = new.producto_id) end;
  else
    new.costo_unit := old.costo_unit;          -- no se cambia a mano
  end if;
  return new;
end $$;
revoke all on function public.costo_renglon() from public, anon, authenticated;
drop trigger if exists trg_costo_renglon on public.pedido_items;
create trigger trg_costo_renglon before insert or update on public.pedido_items
  for each row execute function public.costo_renglon();

-- ---------------------------------------------------------------------
-- 3. Costos desde Excel: [{codigo, nombre, costo}] (costo vacío = se borra)
-- ---------------------------------------------------------------------
create or replace function public.poner_costos(p_filas jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare f jsonb; v_id bigint; v_cod text; v_nom text; v_costo numeric; n int := 0; faltan int := 0;
begin
  if not public.puede('precios') then raise exception 'No autorizado.' using errcode = '42501'; end if;
  if jsonb_typeof(p_filas) is distinct from 'array' then raise exception 'Faltan las filas.' using errcode = 'P0001'; end if;
  if jsonb_array_length(p_filas) > 5000 then raise exception 'Máximo 5000 por envío.' using errcode = 'P0001'; end if;
  for f in select * from jsonb_array_elements(p_filas) loop
    v_cod := nullif(regexp_replace(coalesce(f->>'codigo', ''), '[\s''"]', '', 'g'), '');
    v_nom := left(trim(regexp_replace(coalesce(f->>'nombre', ''), '\s+', ' ', 'g')), 100);
    if nullif(trim(coalesce(f->>'costo', '')), '') is null then v_costo := null;
    elsif trim(f->>'costo') ~ '^[0-9]{1,10}(\.[0-9]{1,4})?$' then v_costo := round((f->>'costo')::numeric, 2);
    else continue;
    end if;
    if v_costo = 0 then v_costo := null; end if;
    v_id := null;
    if v_cod is not null then select id into v_id from public.productos where codigo = v_cod; end if;
    if v_id is null and v_nom <> '' then
      select id into v_id from public.productos where lower(nombre) = lower(v_nom) and (codigo is null or codigo = v_cod) order by id limit 1;
    end if;
    if v_id is null then faltan := faltan + 1; continue; end if;
    update public.productos set costo = v_costo, updated_at = now() where id = v_id and costo is distinct from v_costo;
    if found then n := n + 1; end if;
  end loop;
  return jsonb_build_object('cambiados', n, 'no_encontrados', faltan);
end $$;
revoke all on function public.poner_costos(jsonb) from public, anon;
grant execute on function public.poner_costos(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 4. Proformas
-- ---------------------------------------------------------------------
create table if not exists public.proformas (
  id                     bigint generated always as identity primary key,
  cliente_nombre         text not null check (char_length(cliente_nombre) between 2 and 80),
  cliente_telefono       text check (cliente_telefono ~ '^[0-9 +()-]{8,20}$'),
  cliente_correo         text check (char_length(cliente_correo) <= 120),
  cliente_identificacion text check (char_length(cliente_identificacion) <= 20),
  nota                   text check (char_length(nota) <= 500),
  validez_dias           smallint not null default 8 check (validez_dias between 1 and 90),
  vence                  date not null,
  estado                 text not null default 'abierta' check (estado in ('abierta', 'convertida', 'anulada')),
  pedido_id              bigint references public.pedidos(id) on delete set null,
  total                  numeric(14,2) not null default 0,
  creado_por             uuid default auth.uid(),
  created_at             timestamptz not null default now(),
  updated_at             timestamptz not null default now()
);
create index if not exists proformas_fecha on public.proformas (created_at desc);

create table if not exists public.proforma_items (
  id            bigint generated always as identity primary key,
  proforma_id   bigint not null references public.proformas(id) on delete cascade,
  producto_id   bigint references public.productos(id) on delete set null,
  descripcion   text not null check (char_length(descripcion) between 1 and 120),
  cantidad      numeric(10,2) not null check (cantidad > 0 and cantidad <= 100000),
  precio_unit   numeric(12,2) not null default 0 check (precio_unit >= 0),
  subtotal      numeric(14,2) generated always as (round(cantidad * precio_unit, 2)) stored
);
create index if not exists proforma_items_pf on public.proforma_items (proforma_id);

alter table public.proformas enable row level security;
alter table public.proforma_items enable row level security;
drop policy if exists "proformas_ver" on public.proformas;
create policy "proformas_ver" on public.proformas for select to authenticated using (public.puede('ventas'));
drop policy if exists "proforma_items_ver" on public.proforma_items;
create policy "proforma_items_ver" on public.proforma_items for select to authenticated using (public.puede('ventas'));
revoke all on public.proformas, public.proforma_items from anon, authenticated;
grant select on public.proformas, public.proforma_items to authenticated;      -- cambiar: solo con las funciones de abajo

drop trigger if exists trg_auditoria on public.proformas;
create trigger trg_auditoria after insert or update or delete on public.proformas
  for each row when (auth.uid() is not null) execute function public.registrar_auditoria();

-- nueva (p_id null) o cambiar una abierta: { cliente_nombre, cliente_telefono, cliente_correo,
--   cliente_identificacion, nota, validez_dias, items: [{producto_id, descripcion, cantidad, precio_unit}] }
create or replace function public.guardar_proforma(p_id bigint, p jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_id bigint := p_id; it jsonb; v_dias int; v_nom text; v_tel text; v_cor text; v_ced text; v_nota text;
  v_prod bigint; v_desc text; v_cant numeric; v_precio numeric; v_estado text; v_hoy date;
begin
  if not public.puede('ventas') then raise exception 'No autorizado.' using errcode = '42501'; end if;
  if jsonb_typeof(p) is distinct from 'object' then raise exception 'Proforma inválida.' using errcode = 'P0001'; end if;
  if jsonb_typeof(p->'items') is distinct from 'array' or jsonb_array_length(p->'items') = 0 then
    raise exception 'Agregue al menos un producto.' using errcode = 'P0001';
  end if;
  if jsonb_array_length(p->'items') > 300 then raise exception 'Máximo 300 renglones.' using errcode = 'P0001'; end if;

  v_nom  := left(trim(regexp_replace(coalesce(p->>'cliente_nombre', ''), '\s+', ' ', 'g')), 80);
  v_tel  := nullif(trim(coalesce(p->>'cliente_telefono', '')), '');
  v_cor  := nullif(lower(trim(coalesce(p->>'cliente_correo', ''))), '');
  v_ced  := nullif(regexp_replace(coalesce(p->>'cliente_identificacion', ''), '[^0-9A-Za-z]', '', 'g'), '');
  v_nota := nullif(left(trim(coalesce(p->>'nota', '')), 500), '');
  if char_length(v_nom) < 2 then raise exception 'Escriba el nombre del cliente.' using errcode = 'P0001'; end if;
  if v_tel is not null and v_tel !~ '^[0-9 +()-]{8,20}$' then raise exception 'Revise el teléfono.' using errcode = 'P0001'; end if;
  if v_cor is not null and (v_cor !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or char_length(v_cor) > 120) then
    raise exception 'Revise el correo.' using errcode = 'P0001';
  end if;
  if v_ced is not null and char_length(v_ced) > 20 then raise exception 'Revise la cédula.' using errcode = 'P0001'; end if;
  begin v_dias := coalesce(nullif(p->>'validez_dias', '')::int, 8);
  exception when others then raise exception 'Revise los días de validez.' using errcode = 'P0001'; end;
  if v_dias < 1 or v_dias > 90 then raise exception 'La validez va de 1 a 90 días.' using errcode = 'P0001'; end if;
  v_hoy := (now() at time zone 'America/Costa_Rica')::date;

  if v_id is null then
    insert into public.proformas (cliente_nombre, cliente_telefono, cliente_correo, cliente_identificacion, nota, validez_dias, vence)
    values (v_nom, v_tel, v_cor, v_ced, v_nota, v_dias, v_hoy + v_dias)
    returning id into v_id;
  else
    select estado into v_estado from public.proformas where id = v_id for update;
    if not found then raise exception 'No existe esa proforma.' using errcode = 'P0001'; end if;
    if v_estado <> 'abierta' then raise exception 'Esa proforma ya está %; haga una nueva.', v_estado using errcode = 'P0001'; end if;
    update public.proformas set cliente_nombre = v_nom, cliente_telefono = v_tel, cliente_correo = v_cor,
           cliente_identificacion = v_ced, nota = v_nota, validez_dias = v_dias, vence = v_hoy + v_dias, updated_at = now()
     where id = v_id;
    delete from public.proforma_items where proforma_id = v_id;
  end if;

  for it in select * from jsonb_array_elements(p->'items') loop
    v_prod := nullif(it->>'producto_id', '')::bigint;
    if v_prod is not null and not exists (select 1 from public.productos where id = v_prod) then v_prod := null; end if;
    v_desc := left(trim(coalesce(it->>'descripcion', '')), 120);
    begin
      v_cant := round((it->>'cantidad')::numeric, 2);
      v_precio := round(coalesce(nullif(it->>'precio_unit', ''), '0')::numeric, 2);
    exception when others then raise exception 'Revise la cantidad y el precio de %.', v_desc using errcode = 'P0001'; end;
    if v_desc = '' or v_cant is null or v_cant <= 0 or v_cant > 100000 or v_precio < 0 then
      raise exception 'Cada renglón necesita descripción, cantidad mayor que 0 y precio.' using errcode = 'P0001';
    end if;
    perform public.revisar_precio_venta(v_prod, null, v_precio, v_desc);
    insert into public.proforma_items (proforma_id, producto_id, descripcion, cantidad, precio_unit)
    values (v_id, v_prod, v_desc, v_cant, v_precio);
  end loop;

  update public.proformas set total = (select coalesce(sum(subtotal), 0) from public.proforma_items where proforma_id = v_id)
   where id = v_id;
  return (select jsonb_build_object('id', id, 'total', total, 'vence', vence) from public.proformas where id = v_id);
end $$;
revoke all on function public.guardar_proforma(bigint, jsonb) from public, anon;
grant execute on function public.guardar_proforma(bigint, jsonb) to authenticated;

-- anular (p_anular = true) o volver a abrir una anulada (false)
create or replace function public.anular_proforma(p_id bigint, p_anular boolean default true)
returns void language plpgsql security definer set search_path = '' as $$
declare v_estado text;
begin
  if not public.puede('ventas') then raise exception 'No autorizado.' using errcode = '42501'; end if;
  select estado into v_estado from public.proformas where id = p_id for update;
  if not found then raise exception 'No existe esa proforma.' using errcode = 'P0001'; end if;
  if v_estado = 'convertida' then raise exception 'Esa proforma ya se pasó a venta.' using errcode = 'P0001'; end if;
  update public.proformas set estado = case when p_anular then 'anulada' else 'abierta' end, updated_at = now() where id = p_id;
end $$;
revoke all on function public.anular_proforma(bigint, boolean) from public, anon;
grant execute on function public.anular_proforma(bigint, boolean) to authenticated;

-- se pasó a venta: queda unida a esa venta
create or replace function public.proforma_a_venta(p_id bigint, p_pedido bigint)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.puede('ventas') then raise exception 'No autorizado.' using errcode = '42501'; end if;
  if not exists (select 1 from public.pedidos where id = p_pedido) then raise exception 'No existe esa venta.' using errcode = 'P0001'; end if;
  update public.proformas set estado = 'convertida', pedido_id = p_pedido, updated_at = now()
   where id = p_id and estado = 'abierta';
end $$;
revoke all on function public.proforma_a_venta(bigint, bigint) from public, anon;
grant execute on function public.proforma_a_venta(bigint, bigint) to authenticated;

-- ---------------------------------------------------------------------
-- 5. Reporte de ganancia (sin IVA: el IVA es de Hacienda)
--    Ventas no anuladas del periodo, menos lo devuelto. Los renglones
--    vendidos antes de tener costo usan el costo de hoy (se avisa).
-- ---------------------------------------------------------------------
create or replace function public.reporte_ganancia(p_desde date, p_hasta date)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare d date := least(p_desde, p_hasta); h date := greatest(p_desde, p_hasta); r jsonb;
begin
  if not public.puede('reportes') then raise exception 'No autorizado.' using errcode = '42501'; end if;
  if h - d > 800 then raise exception 'Escoja un periodo de máximo dos años.' using errcode = 'P0001'; end if;

  with v as (
    select p.id, p.codigo, p.created_at, p.cliente_nombre, p.total from public.pedidos p
     where p.estado <> 'anulada' and not p.saldo_inicial
       and (p.created_at at time zone 'America/Costa_Rica')::date between d and h
  ),
  dev as (
    select di.pedido_item_id, sum(di.cantidad) as cant, sum(di.subtotal) as monto
      from public.devolucion_items di join public.pedido_items i on i.id = di.pedido_item_id join v on v.id = i.pedido_id
     group by di.pedido_item_id
  ),
  l as (
    select i.pedido_id, i.producto_id, coalesce(pr.nombre, i.descripcion) as nombre, pr.codigo, pr.categoria_id,
           greatest(i.cantidad - coalesce(dv.cant, 0), 0) as cant,
           greatest(i.subtotal - coalesce(dv.monto, 0), 0) as venta_iva,
           coalesce(i.costo_unit, pr.costo) as costo_u,
           i.costo_unit is null and pr.costo is not null as costo_hoy,
           1 + public.tarifa_iva(pr.iva_codigo) / 100 as f
      from public.pedido_items i join v on v.id = i.pedido_id
      left join public.productos pr on pr.id = i.producto_id
      left join dev dv on dv.pedido_item_id = i.id
     where i.descripcion not like 'Envío a domicilio:%'
  ),
  c as (
    select l.*, round(venta_iva / f, 2) as venta,
           case when costo_u is not null then round(costo_u * cant / f, 2) end as costo
      from l where cant > 0
  ),
  prod as (
    select producto_id, max(nombre) as nombre, max(codigo) as codigo, max(categoria_id) as categoria_id,
           sum(cant) as cantidad, sum(venta) as venta, sum(costo) as costo,
           sum(venta) filter (where costo is not null) as venta_con_costo,
           bool_or(costo is null) as sin_costo, bool_or(costo_hoy) as costo_hoy
      from c group by producto_id, case when producto_id is null then nombre end
  ),
  cat as (
    select coalesce(ca.nombre, 'Sin categoría') as nombre, sum(c.venta) as venta,
           sum(c.venta) filter (where c.costo is not null) as venta_con_costo, sum(c.costo) as costo
      from c left join public.categorias ca on ca.id = c.categoria_id group by 1
  ),
  ven as (
    select v.id, v.codigo, v.created_at, v.cliente_nombre, sum(c.venta) as venta,
           sum(c.venta) filter (where c.costo is not null) as venta_con_costo, sum(c.costo) as costo,
           bool_or(c.costo is null) as sin_costo
      from v join c on c.pedido_id = v.id group by v.id, v.codigo, v.created_at, v.cliente_nombre
  )
  select jsonb_build_object(
    'desde', d, 'hasta', h,
    'ventas', (select count(*) from ven),
    'venta', (select coalesce(sum(venta), 0) from c),
    'venta_con_costo', (select coalesce(sum(venta), 0) from c where costo is not null),
    'costo', (select coalesce(sum(costo), 0) from c),
    'costo_hoy', (select count(*) from c where costo_hoy),
    'devuelto', (select coalesce(sum(monto), 0) from dev),
    'productos', coalesce((select jsonb_agg(jsonb_build_object('id', producto_id, 'nombre', nombre, 'codigo', codigo,
        'cantidad', cantidad, 'venta', venta, 'costo', costo, 'venta_con_costo', venta_con_costo,
        'sin_costo', sin_costo, 'costo_hoy', costo_hoy) order by coalesce(venta_con_costo - costo, 0) desc, venta desc)
        from (select * from prod order by venta desc limit 5000) x), '[]'::jsonb),
    'categorias', coalesce((select jsonb_agg(jsonb_build_object('nombre', nombre, 'venta', venta, 'costo', costo,
        'venta_con_costo', venta_con_costo) order by coalesce(venta_con_costo - costo, 0) desc, venta desc) from cat), '[]'::jsonb),
    'por_venta', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'codigo', codigo, 'fecha', created_at, 'cliente', cliente_nombre,
        'venta', venta, 'costo', costo, 'venta_con_costo', venta_con_costo, 'sin_costo', sin_costo) order by created_at desc)
        from (select * from ven order by created_at desc limit 1500) x), '[]'::jsonb)
  ) into r;
  return r;
end $$;
revoke all on function public.reporte_ganancia(date, date) from public, anon;
grant execute on function public.reporte_ganancia(date, date) to authenticated;

-- realtime no hace falta: la lista de proformas se lee al abrirla
