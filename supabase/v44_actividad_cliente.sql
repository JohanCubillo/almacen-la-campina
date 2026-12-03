-- =========================================================
--  v44 · Actividad económica del cliente (la trae Hacienda al escribir la cédula)
--  Se guarda en el cliente y en los datos de la factura, y sale en la factura electrónica
--  (CodigoActividadReceptor, para que el cliente pueda usarla como gasto o crédito fiscal).
-- =========================================================
alter table public.clientes add column if not exists actividad text;
alter table public.clientes drop constraint if exists clientes_actividad_check;
alter table public.clientes add constraint clientes_actividad_check check (actividad is null or actividad ~ '^([0-9]{4}\.[0-9]|[0-9]{6})$');

alter table public.facturas add column if not exists actividad text;
alter table public.facturas drop constraint if exists facturas_actividad_check;
alter table public.facturas add constraint facturas_actividad_check check (actividad is null or actividad ~ '^([0-9]{4}\.[0-9]|[0-9]{6})$');

create or replace view public.v_clientes_credito with (security_invoker = true) as
 select c.id, c.nombre, c.tipo_id, c.identificacion, c.telefono, c.correo, c.limite, c.plazo_dias, c.activo, c.nota,
        c.created_at, c.updated_at,
        coalesce(s.saldo, 0::numeric) as saldo,
        coalesce(s.vencido, 0::numeric) as vencido,
        coalesce(s.abiertas, 0::bigint) as abiertas,
        s.vence_primero, s.ultima_compra,
        case when c.limite is null then null::numeric else greatest(c.limite - coalesce(s.saldo, 0::numeric), 0::numeric) end as disponible,
        c.tipo_precio, c.descuento, c.exoneracion,
        c.actividad
   from public.clientes c
   left join lateral (
     select sum(greatest(p.total - p.pagado_registrado, 0::numeric)) as saldo,
            sum(greatest(p.total - p.pagado_registrado, 0::numeric)) filter (where p.vence < (now() at time zone 'America/Costa_Rica')::date) as vencido,
            count(*) filter (where (p.total - p.pagado_registrado) > 0::numeric) as abiertas,
            min(p.vence) filter (where (p.total - p.pagado_registrado) > 0::numeric) as vence_primero,
            max(p.created_at) as ultima_compra
       from public.pedidos p
      where p.cliente_id = c.id and p.credito and p.estado <> 'anulada') s on true;

-- estas tablas dan permiso columna por columna: la nueva también
grant insert (actividad), update (actividad) on public.clientes to authenticated;
grant insert (actividad), update (actividad) on public.facturas to authenticated;
