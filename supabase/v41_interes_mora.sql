-- =====================================================================
-- ALMACÉN LA CAMPIÑA · v41 · INTERÉS POR MORA (SE MUESTRA, NO SE COBRA)
-- Corra este archivo DESPUÉS de v40_reemplazo_rechazados.sql. Se puede
-- correr las veces que quiera.
--
-- En Datos del negocio el administrador enciende "Calcular interés por mora",
-- con el porcentaje MENSUAL y los días de gracia. Viene apagado.
-- El interés es simple (sin interés sobre interés), día por día, solo sobre lo
-- que se debe después del vencimiento más los días de gracia; cada abono baja
-- la base desde el día en que se hizo. Solo se muestra: no cambia el saldo.
-- =====================================================================

alter table public.ajustes drop constraint if exists ajuste_clave_valida;
alter table public.ajustes add constraint ajuste_clave_valida check (clave in (
  'telefono','whatsapp','telefono2','direccion','horario','horario_semana','facebook','aviso',
  'sinpe_numero','sinpe_titular','envio_activo','envio_zonas','envio_nota','condiciones_credito',
  'interes_mora_activo','interes_mora_pct','interes_mora_gracia'));
alter table public.ajustes drop constraint if exists ajuste_interes;
alter table public.ajustes add constraint ajuste_interes check (
  (clave <> 'interes_mora_activo' or valor in ('si','no')) and
  (clave <> 'interes_mora_pct' or valor = '' or (valor ~ '^[0-9]{1,2}(\.[0-9]{1,2})?$' and valor::numeric <= 10)) and
  (clave <> 'interes_mora_gracia' or (valor ~ '^[0-9]{1,3}$' and valor::int <= 365)));
insert into public.ajustes (clave, valor) values ('interes_mora_activo', 'no'), ('interes_mora_pct', ''), ('interes_mora_gracia', '0')
  on conflict (clave) do nothing;

-- Interés de cada venta a crédito vencida que todavía debe algo (p_cliente vacío = todos los clientes)
create or replace function public.interes_mora(p_cliente bigint default null)
returns table (pedido_id bigint, cliente_id bigint, dias_mora int, base numeric, interes numeric)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_hoy date := (now() at time zone 'America/Costa_Rica')::date;
  v_pct numeric; v_gracia int; v_dia numeric;
  r record; pg record; v_saldo numeric; v_desde date; v_int numeric;
begin
  if not (public.puede('credito') or public.puede('reportes')) then
    raise exception 'No tiene permiso para esto.' using errcode = '42501';
  end if;
  if coalesce((select valor from public.ajustes where clave = 'interes_mora_activo'), 'no') <> 'si' then return; end if;
  v_pct := nullif((select valor from public.ajustes where clave = 'interes_mora_pct'), '')::numeric;
  if v_pct is null or v_pct <= 0 then return; end if;
  v_gracia := coalesce(nullif((select valor from public.ajustes where clave = 'interes_mora_gracia'), '')::int, 0);
  v_dia := v_pct / 100 / 30;                                  -- porcentaje mensual → por día (mes de 30 días)

  for r in
    select p.id, p.cliente_id, p.total, p.vence from public.pedidos p
     where p.credito and p.estado <> 'anulada' and p.vence is not null
       and p.vence + v_gracia < v_hoy and p.total - p.pagado_registrado > 0.005
       and (p_cliente is null or p.cliente_id = p_cliente)
  loop
    v_desde := r.vence + v_gracia;
    -- lo que se debía el día que empezó la mora
    select r.total - coalesce(sum(x.monto), 0) into v_saldo from public.pagos x
     where x.pedido_id = r.id and not x.anulado and (coalesce(x.fecha, x.created_at) at time zone 'America/Costa_Rica')::date <= v_desde;
    v_int := 0;
    -- cada abono posterior baja la base desde su fecha
    for pg in
      select (coalesce(x.fecha, x.created_at) at time zone 'America/Costa_Rica')::date d, sum(x.monto) m from public.pagos x
       where x.pedido_id = r.id and not x.anulado and (coalesce(x.fecha, x.created_at) at time zone 'America/Costa_Rica')::date > v_desde
         and (coalesce(x.fecha, x.created_at) at time zone 'America/Costa_Rica')::date <= v_hoy
       group by 1 order by 1
    loop
      v_int := v_int + greatest(v_saldo, 0) * v_dia * (pg.d - v_desde);
      v_saldo := v_saldo - pg.m;
      v_desde := pg.d;
    end loop;
    v_int := v_int + greatest(v_saldo, 0) * v_dia * (v_hoy - v_desde);
    pedido_id := r.id; cliente_id := r.cliente_id; dias_mora := v_hoy - r.vence;
    base := round(greatest(v_saldo, 0), 2); interes := round(v_int);
    return next;
  end loop;
end $$;
revoke all on function public.interes_mora(bigint) from public, anon;
grant execute on function public.interes_mora(bigint) to authenticated;
