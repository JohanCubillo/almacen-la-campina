-- =====================================================================
-- ALMACÉN LA CAMPIÑA · v33 · ARREGLO DEL PIN AL COBRAR
-- Corra este archivo DESPUÉS de v32_pin_cobro.sql. Se puede correr las
-- veces que quiera.
--
-- Antes, un pago con la nota "Registrado sin internet" pasaba sin PIN y sin
-- quedar marcado como "Cobrado sin internet" (con el panel no pasaba, pero
-- sí escribiéndole directo a la base). Ahora:
-- - Solo se salta el PIN lo que de verdad viene marcado como sin internet
--   (el panel siempre lo marca: ventas, pagos y abonos hechos sin conexión).
-- - Todo pago que se salta el PIN queda con la etiqueta "Cobrado sin
--   internet", para que el administrador lo vea.
-- =====================================================================

do $$
begin
  if to_regclass('public.pines') is null then
    raise exception 'Primero corra v32_pin_cobro.sql.';
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 1. PIN al cobrar: sin la excepción por la nota
-- ---------------------------------------------------------------------
create or replace function public.pin_al_cobrar()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_pide boolean; v_ok timestamptz;
begin
  if auth.uid() is null then return new; end if;
  select pide and hash is not null, ok_hasta into v_pide, v_ok from public.pines where user_id = auth.uid();
  if not coalesce(v_pide, false) then return new; end if;
  -- lo cobrado sin internet ya lo revisó el panel en esa compu: pasa, pero queda marcado
  if coalesce(new.sin_internet, false)
     or coalesce(current_setting('lc.pago_sin_internet', true), '') = 'si' then
    new.sin_internet := true;
    return new;
  end if;
  if v_ok is null or v_ok < now() then
    raise exception 'Ponga su PIN para cobrar.' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function public.pin_al_cobrar() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 2. "Solo el administrador cobra": tampoco acepta la nota como prueba
-- ---------------------------------------------------------------------
create or replace function public.cobro_solo_admin()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_offline boolean;
begin
  -- lo de la página (clientes sin cuenta) y lo que hace el sistema no pasa por aquí
  if auth.uid() is null or not public.solo_admin_cobra() or public.es_administrador() then
    if tg_op = 'INSERT' and coalesce(current_setting('lc.pago_sin_internet', true), '') = 'si' then new.sin_internet := true; end if;
    return new;
  end if;

  if tg_op = 'INSERT' then
    v_offline := coalesce(new.sin_internet, false)
              or coalesce(current_setting('lc.pago_sin_internet', true), '') = 'si';
    if not v_offline then
      raise exception 'Solo el administrador cobra. Guarde la venta con “Enviar a cobrar”.' using errcode = '42501';
    end if;
    new.sin_internet := true;
    return new;
  end if;

  -- UPDATE: marcar "Ya lo vi en el banco" también es cobrar
  if coalesce(new.verificado, false) and not coalesce(old.verificado, false) then
    raise exception 'Solo el administrador marca los pagos como vistos en el banco.' using errcode = '42501';
  end if;
  new.sin_internet := old.sin_internet;
  return new;
end $$;
revoke all on function public.cobro_solo_admin() from public, anon, authenticated;
