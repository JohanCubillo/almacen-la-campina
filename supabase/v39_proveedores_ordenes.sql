-- =====================================================================
-- ALMACÉN LA CAMPIÑA · v39 · HISTORIAL POR PROVEEDOR Y ÓRDENES DE COMPRA
-- Corra este archivo DESPUÉS de v38_condiciones_credito.sql. Se puede
-- correr las veces que quiera.
--
-- 1. proveedor_historial: todo lo que se le ha comprado a un proveedor
--    (facturas con sus líneas, pagos y si está pagada, por vencer o vencida).
-- 2. Órdenes de compra: el pedido que se le hace al proveedor. Se imprime o
--    se manda por WhatsApp y, cuando llega la mercadería, se convierte en la
--    entrada de mercadería.
-- Quién puede: administrador o empleado con permiso "Compras y proveedores"
-- o "Inventario" (ver el historial también "Reportes").
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Historial de un proveedor
-- ---------------------------------------------------------------------
-- Las entradas viejas sin proveedor_id se toman por el nombre escrito.
create or replace function public.proveedor_historial(p_id bigint, p_desde date default null, p_hasta date default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_prov record; v_hoy date := (now() at time zone 'America/Costa_Rica')::date; v_res jsonb;
begin
  if not (public.puede('compras') or public.puede('inventario') or public.puede('reportes')) then
    raise exception 'No tiene permiso para esto.' using errcode = '42501';
  end if;
  select * into v_prov from public.proveedores where id = p_id;
  if v_prov.id is null then raise exception 'Ese proveedor no existe.' using errcode = 'P0001'; end if;

  with ent as (
    select en.* from public.entradas en
     where (en.proveedor_id = v_prov.id or (en.proveedor_id is null and lower(trim(en.proveedor)) = lower(trim(v_prov.nombre))))
       and (p_desde is null or en.fecha >= p_desde)
       and (p_hasta is null or en.fecha <= p_hasta)
     order by en.fecha desc, en.id desc
     limit 2000
  )
  select jsonb_build_object(
    'proveedor', jsonb_build_object('id', v_prov.id, 'nombre', v_prov.nombre, 'telefono', v_prov.telefono, 'identificacion', v_prov.identificacion,
                                    'dias_credito', v_prov.dias_credito, 'contacto', v_prov.contacto),
    'hoy', v_hoy,
    'compras', coalesce(jsonb_agg(jsonb_build_object(
        'id', e.id, 'fecha', e.fecha, 'documento', e.documento, 'nota', e.nota, 'estado', e.estado,
        'condicion', e.condicion, 'vence', e.vence, 'total_costo', e.total_costo, 'total_factura', e.total_factura, 'saldo', e.saldo,
        'situacion', case when e.estado = 'anulada' then 'anulada'
                          when e.condicion = 'contado' then 'contado'
                          when e.saldo <= 0 then 'pagada'
                          when e.vence < v_hoy then 'vencida'
                          when e.vence <= v_hoy + 5 then 'vence_pronto'
                          else 'pendiente' end,
        'orden_id', (select o.id from public.ordenes_compra o where o.entrada_id = e.id limit 1),
        'lineas', (select coalesce(jsonb_agg(jsonb_build_object(
                      'producto_id', it.producto_id, 'nombre', pr.nombre, 'codigo', pr.codigo, 'unidad', pr.unidad,
                      'cantidad', it.cantidad, 'costo', it.costo_unit, 'existencia', pr.existencia) order by it.id), '[]'::jsonb)
                     from public.entrada_items it join public.productos pr on pr.id = it.producto_id
                    where it.entrada_id = e.id),
        'pagos', (select coalesce(jsonb_agg(jsonb_build_object('fecha', pg.fecha, 'monto', pg.monto, 'metodo', pg.metodo, 'referencia', pg.referencia)
                                             order by pg.fecha, pg.id), '[]'::jsonb)
                    from public.pagos_proveedor pg where pg.entrada_id = e.id and not pg.anulado)
      ) order by e.fecha desc, e.id desc), '[]'::jsonb)
  ) into v_res
  from ent e;
  return v_res;
end $$;
revoke all on function public.proveedor_historial(bigint, date, date) from public, anon;
grant execute on function public.proveedor_historial(bigint, date, date) to authenticated;

-- ---------------------------------------------------------------------
-- 2. Órdenes de compra
-- ---------------------------------------------------------------------
create table if not exists public.ordenes_compra (
  id                bigint generated always as identity primary key,
  proveedor_id      bigint not null references public.proveedores(id) on delete restrict,
  fecha             date not null default ((now() at time zone 'America/Costa_Rica')::date),
  estado            text not null default 'pendiente' check (estado in ('pendiente','recibida','anulada')),
  nota              text check (char_length(nota) <= 300),
  productos         int not null default 0,
  total_estimado    numeric(14,2) not null default 0,
  entrada_id        bigint references public.entradas(id) on delete set null,
  motivo_anulacion  text check (char_length(motivo_anulacion) <= 300),
  enviada_at        timestamptz,
  recibida_at       timestamptz,
  anulada_at        timestamptz,
  hecho_por         uuid default auth.uid(),
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);
create table if not exists public.orden_items (
  id           bigint generated always as identity primary key,
  orden_id     bigint not null references public.ordenes_compra(id) on delete cascade,
  producto_id  bigint not null references public.productos(id) on delete restrict,
  cantidad     numeric(12,2) not null check (cantidad > 0 and cantidad <= 10000000),
  costo_ref    numeric(12,2) check (costo_ref >= 0)
);
create index if not exists orden_items_orden on public.orden_items (orden_id);
create index if not exists ordenes_compra_estado on public.ordenes_compra (estado, fecha desc, id desc);
create index if not exists ordenes_compra_proveedor on public.ordenes_compra (proveedor_id, fecha desc);
create unique index if not exists ordenes_compra_entrada on public.ordenes_compra (entrada_id) where entrada_id is not null;

drop trigger if exists trg_ordenes_compra_updated on public.ordenes_compra;
create trigger trg_ordenes_compra_updated before update on public.ordenes_compra
  for each row execute function public.tocar_updated_at();

alter table public.ordenes_compra enable row level security;
alter table public.orden_items enable row level security;
drop policy if exists "ordenes_ver" on public.ordenes_compra;
drop policy if exists "orden_items_ver" on public.orden_items;
create policy "ordenes_ver" on public.ordenes_compra for select to authenticated
  using (public.puede('compras') or public.puede('inventario'));
create policy "orden_items_ver" on public.orden_items for select to authenticated
  using (public.puede('compras') or public.puede('inventario'));
revoke all on public.ordenes_compra, public.orden_items from anon, authenticated;
grant select on public.ordenes_compra, public.orden_items to authenticated;   -- escribir: solo con las funciones de abajo

do $$
begin
  if to_regprocedure('public.registrar_auditoria()') is not null then
    drop trigger if exists trg_auditoria on public.ordenes_compra;
    create trigger trg_auditoria after insert or update or delete on public.ordenes_compra
      for each row execute function public.registrar_auditoria();
  end if;
end $$;

-- p = {"id" (vacío = nueva), "proveedor_id", "nota", "items": [{"producto_id", "cantidad", "costo"}]}
create or replace function public.orden_guardar(p jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_id bigint := nullif(p ->> 'id', '')::bigint; v_est text; v_prov bigint; it jsonb; v_n int := 0; v_total numeric := 0;
  v_cant numeric; v_costo numeric; v_pid bigint;
  num constant text := '^[0-9]{1,10}(\.[0-9]{1,2})?$';
begin
  if not (public.puede('compras') or public.puede('inventario')) then raise exception 'No tiene permiso para esto.' using errcode = '42501'; end if;
  select id into v_prov from public.proveedores where id = nullif(p ->> 'proveedor_id', '')::bigint;
  if v_prov is null then raise exception 'Escoja el proveedor.' using errcode = 'P0001'; end if;
  if jsonb_typeof(p -> 'items') <> 'array' or jsonb_array_length(p -> 'items') = 0 then
    raise exception 'Agregue al menos un producto.' using errcode = 'P0001';
  end if;
  if jsonb_array_length(p -> 'items') > 300 then raise exception 'Máximo 300 productos por orden.' using errcode = 'P0001'; end if;

  if v_id is null then
    insert into public.ordenes_compra (proveedor_id, nota) values (v_prov, nullif(left(trim(coalesce(p ->> 'nota', '')), 300), ''))
    returning id into v_id;
  else
    select estado into v_est from public.ordenes_compra where id = v_id for update;
    if v_est is null then raise exception 'Esa orden no existe.' using errcode = 'P0001'; end if;
    if v_est <> 'pendiente' then raise exception 'Esa orden ya está %; no se puede cambiar.', v_est using errcode = 'P0001'; end if;
    update public.ordenes_compra set proveedor_id = v_prov, nota = nullif(left(trim(coalesce(p ->> 'nota', '')), 300), '') where id = v_id;
    delete from public.orden_items where orden_id = v_id;
  end if;

  for it in select * from jsonb_array_elements(p -> 'items') loop
    if coalesce(it ->> 'cantidad', '') !~ num then raise exception 'Revise las cantidades.' using errcode = 'P0001'; end if;
    v_cant := (it ->> 'cantidad')::numeric;
    if v_cant <= 0 then raise exception 'Las cantidades tienen que ser mayores que 0.' using errcode = 'P0001'; end if;
    if coalesce(it ->> 'costo', '') = '' then v_costo := null;
    elsif (it ->> 'costo') !~ num then raise exception 'Revise los costos.' using errcode = 'P0001';
    else v_costo := (it ->> 'costo')::numeric; end if;
    select id into v_pid from public.productos where id = nullif(it ->> 'producto_id', '')::bigint;
    if v_pid is null then raise exception 'Un producto de la orden ya no existe.' using errcode = 'P0001'; end if;
    insert into public.orden_items (orden_id, producto_id, cantidad, costo_ref) values (v_id, v_pid, v_cant, v_costo);
    v_n := v_n + 1; v_total := v_total + v_cant * coalesce(v_costo, 0);
  end loop;
  update public.ordenes_compra set productos = v_n, total_estimado = round(v_total, 2) where id = v_id;
  return jsonb_build_object('id', v_id, 'productos', v_n, 'total_estimado', round(v_total, 2));
end $$;
revoke all on function public.orden_guardar(jsonb) from public, anon;
grant execute on function public.orden_guardar(jsonb) to authenticated;

-- Se anota cuándo se mandó (impresa o por WhatsApp); solo informativo
create or replace function public.orden_enviada(p_id bigint)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not (public.puede('compras') or public.puede('inventario')) then raise exception 'No tiene permiso para esto.' using errcode = '42501'; end if;
  update public.ordenes_compra set enviada_at = coalesce(enviada_at, now()) where id = p_id and estado = 'pendiente';
end $$;
revoke all on function public.orden_enviada(bigint) from public, anon;
grant execute on function public.orden_enviada(bigint) to authenticated;

create or replace function public.orden_anular(p_id bigint, p_motivo text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_est text;
begin
  if not (public.puede('compras') or public.puede('inventario')) then raise exception 'No tiene permiso para esto.' using errcode = '42501'; end if;
  if char_length(trim(coalesce(p_motivo, ''))) < 3 then raise exception 'Escriba el motivo.' using errcode = 'P0001'; end if;
  select estado into v_est from public.ordenes_compra where id = p_id for update;
  if v_est is null then raise exception 'Esa orden no existe.' using errcode = 'P0001'; end if;
  if v_est <> 'pendiente' then raise exception 'Esa orden ya está %.', v_est using errcode = 'P0001'; end if;
  update public.ordenes_compra set estado = 'anulada', motivo_anulacion = left(trim(p_motivo), 300), anulada_at = now() where id = p_id;
end $$;
revoke all on function public.orden_anular(bigint, text) from public, anon;
grant execute on function public.orden_anular(bigint, text) to authenticated;

-- Al guardar la entrada que se hizo con la orden: la orden queda recibida
create or replace function public.orden_recibida(p_id bigint, p_entrada_id bigint)
returns void language plpgsql security definer set search_path = '' as $$
declare o record; e record;
begin
  if not (public.puede('compras') or public.puede('inventario')) then raise exception 'No tiene permiso para esto.' using errcode = '42501'; end if;
  select * into o from public.ordenes_compra where id = p_id for update;
  if o.id is null then raise exception 'Esa orden no existe.' using errcode = 'P0001'; end if;
  if o.estado <> 'pendiente' then raise exception 'Esa orden ya está %.', o.estado using errcode = 'P0001'; end if;
  select id, estado, proveedor_id into e from public.entradas where id = p_entrada_id;
  if e.id is null or e.estado <> 'aplicada' then raise exception 'Esa entrada no existe o está anulada.' using errcode = 'P0001'; end if;
  if e.proveedor_id is not null and e.proveedor_id <> o.proveedor_id then
    raise exception 'La entrada es de otro proveedor.' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.ordenes_compra where entrada_id = p_entrada_id and id <> p_id) then
    raise exception 'Esa entrada ya está unida a otra orden.' using errcode = 'P0001';
  end if;
  update public.ordenes_compra set estado = 'recibida', entrada_id = p_entrada_id, recibida_at = now() where id = p_id;
end $$;
revoke all on function public.orden_recibida(bigint, bigint) from public, anon;
grant execute on function public.orden_recibida(bigint, bigint) to authenticated;

-- Si se anula la entrada, la orden vuelve a quedar pendiente
create or replace function public.orden_al_anular_entrada()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.estado = 'anulada' and old.estado <> 'anulada' then
    update public.ordenes_compra set estado = 'pendiente', entrada_id = null, recibida_at = null where entrada_id = new.id and estado = 'recibida';
  end if;
  return new;
end $$;
revoke all on function public.orden_al_anular_entrada() from public, anon, authenticated;
drop trigger if exists trg_orden_entrada_anulada on public.entradas;
create trigger trg_orden_entrada_anulada after update of estado on public.entradas
  for each row execute function public.orden_al_anular_entrada();
