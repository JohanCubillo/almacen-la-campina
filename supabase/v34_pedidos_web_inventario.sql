-- =====================================================================
-- ALMACÉN LA CAMPIÑA · v34 · LOS PEDIDOS DE LA PÁGINA NO BAJAN EXISTENCIA
--                              HASTA QUE ALGUIEN DEL ALMACÉN LOS ABRE
-- Corra este archivo DESPUÉS de v33_pin_arreglo.sql. Se puede correr las
-- veces que quiera.
--
-- Antes, cada pedido de la página bajaba la existencia apenas entraba.
-- Alguien con mala intención podía mandar pedidos falsos (999 unidades de
-- 60 productos cada uno) y dejar la tienda "agotada" en pocos minutos.
-- Ahora:
-- - El pedido de la página entra sin tocar la existencia.
-- - La existencia baja cuando alguien del almacén lo abre en el panel
--   (el panel lo marca como visto) o le cambia el estado.
-- - Si se anula o se borra antes de abrirlo, no se devuelve nada (nunca se
--   rebajó).
-- - Los pedidos que ya existían quedan como estaban (ya rebajaron).
-- - No cambia nada en el panel ni en la tienda.
-- =====================================================================

do $$
begin
  if to_regprocedure('public._inv_mover(bigint,numeric,text,bigint,bigint,text,boolean)') is null then
    raise exception 'Primero corra v12_inventario.sql.';
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 1. ¿Ya se rebajó la existencia de este pedido?
--    (los pedidos viejos y los del panel: sí; los nuevos de la página: no)
-- ---------------------------------------------------------------------
alter table public.pedidos add column if not exists inv_aplicado boolean not null default true;
-- nadie la cambia desde la página ni el panel: solo los disparadores de abajo
revoke update (inv_aplicado) on public.pedidos from anon, authenticated;

create or replace function public.inv_web_pendiente()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.inv_aplicado := new.origen is distinct from 'web';
  return new;
end $$;
revoke all on function public.inv_web_pendiente() from public, anon, authenticated;
drop trigger if exists trg_inv_web_pendiente on public.pedidos;
create trigger trg_inv_web_pendiente before insert on public.pedidos
  for each row execute function public.inv_web_pendiente();

-- ---------------------------------------------------------------------
-- 2. Al abrirlo alguien del almacén (o cambiarle el estado): se rebaja
-- ---------------------------------------------------------------------
create or replace function public.inv_web_aplicar()
returns trigger language plpgsql security definer set search_path = '' as $$
declare r record;
begin
  if new.inv_aplicado is distinct from old.inv_aplicado then
    new.inv_aplicado := old.inv_aplicado;            -- solo se cambia aquí abajo
  end if;
  if old.inv_aplicado or auth.uid() is null then return new; end if;   -- ya rebajado, o lo hizo la página
  if new.estado = 'anulada' then return new; end if;                   -- anulado sin abrir: nada que rebajar
  if not (coalesce(new.revisado, false) or new.estado is distinct from old.estado) then return new; end if;

  new.inv_aplicado := true;
  -- si estaba anulado y se vuelve a abrir, el rebajo lo hace inv_por_anulacion
  if old.estado <> 'anulada' then
    for r in select producto_id, cantidad from public.pedido_items where pedido_id = new.id loop
      perform public._inv_mover(r.producto_id, -r.cantidad, 'venta', new.id, null, null, false);
    end loop;
  end if;
  return new;
end $$;
revoke all on function public.inv_web_aplicar() from public, anon, authenticated;
drop trigger if exists trg_inv_web_aplicar on public.pedidos;
create trigger trg_inv_web_aplicar before update on public.pedidos
  for each row execute function public.inv_web_aplicar();

-- ---------------------------------------------------------------------
-- 3. Renglones, anulación y borrado: no tocan lo que nunca se rebajó
--    (igual que en v12, con una revisión más al principio)
-- ---------------------------------------------------------------------
create or replace function public.inv_por_renglon()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_pedido bigint := case when tg_op = 'DELETE' then old.pedido_id else new.pedido_id end;
  v_estado text; v_aplicado boolean;
begin
  -- al borrar una venta entera, la devolución la hace inv_por_borrado (una sola vez)
  if tg_op = 'DELETE' and position(',' || v_pedido || ',' in coalesce(current_setting('lc.inv_borrando', true), '')) > 0 then return null; end if;
  select estado, inv_aplicado into v_estado, v_aplicado from public.pedidos where id = v_pedido;
  if v_estado = 'anulada' then return null; end if;        -- una venta anulada ya devolvió su mercadería
  if not coalesce(v_aplicado, true) then return null; end if;   -- pedido de la página sin abrir (v34)
  if tg_op = 'INSERT' then
    perform public._inv_mover(new.producto_id, -new.cantidad, 'venta', new.pedido_id, null, null, false);
  elsif tg_op = 'DELETE' then
    perform public._inv_mover(old.producto_id, old.cantidad, 'venta_cambio', old.pedido_id, null, null, false);
  elsif new.producto_id is distinct from old.producto_id or new.cantidad <> old.cantidad then
    perform public._inv_mover(old.producto_id, old.cantidad, 'venta_cambio', old.pedido_id, null, null, false);
    perform public._inv_mover(new.producto_id, -new.cantidad, 'venta', new.pedido_id, null, null, false);
  end if;
  return null;
end $$;
revoke all on function public.inv_por_renglon() from public, anon, authenticated;

create or replace function public.inv_por_anulacion()
returns trigger language plpgsql security definer set search_path = '' as $$
declare r record;
begin
  if not new.inv_aplicado then return null; end if;         -- pedido de la página sin abrir (v34)
  if new.estado = 'anulada' and old.estado <> 'anulada' then
    for r in select producto_id, cantidad from public.pedido_items where pedido_id = new.id loop
      perform public._inv_mover(r.producto_id, r.cantidad, 'anulacion', new.id, null, left(new.motivo_anulacion, 300), false);
    end loop;
  elsif old.estado = 'anulada' and new.estado <> 'anulada' then
    for r in select producto_id, cantidad from public.pedido_items where pedido_id = new.id loop
      perform public._inv_mover(r.producto_id, -r.cantidad, 'venta', new.id, null, null, false);
    end loop;
  end if;
  return null;
end $$;
revoke all on function public.inv_por_anulacion() from public, anon, authenticated;

create or replace function public.inv_por_borrado()
returns trigger language plpgsql security definer set search_path = '' as $$
declare r record;
begin
  if old.estado <> 'anulada' and old.inv_aplicado then
    for r in select producto_id, cantidad from public.pedido_items where pedido_id = old.id loop
      perform public._inv_mover(r.producto_id, r.cantidad, 'venta_borrada', old.id, null, null, false);
    end loop;
  end if;
  perform set_config('lc.inv_borrando', coalesce(nullif(current_setting('lc.inv_borrando', true), ''), ',') || old.id || ',', true);
  return old;
end $$;
revoke all on function public.inv_por_borrado() from public, anon, authenticated;
