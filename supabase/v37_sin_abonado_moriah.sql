-- =====================================================================
-- ALMACÉN LA CAMPIÑA · v37 · SE QUITA "ABONADO EN MORIAH"
-- Corra este archivo DESPUÉS de v36_copia_local.sql. Se puede correr las
-- veces que quiera.
--
-- El medio de pago "Abonado en Moriah" (metodo = 'anterior') ya no existe.
-- Los saldos de Moriah se cargan ya rebajados con "Importar saldos
-- anteriores", así que no hace falta anotar abonos viejos como pagos.
-- Si ya hay pagos con ese método, el archivo se detiene sin cambiar nada.
-- =====================================================================

do $$
begin
  if exists (select 1 from public.pagos where metodo = 'anterior') then
    raise exception 'Hay pagos anotados como "Abonado en Moriah". Anúlelos o cámbielos antes de correr este archivo.';
  end if;
end $$;

alter table public.pagos drop constraint if exists pagos_metodo_check;
alter table public.pagos add constraint pagos_metodo_check
  check (metodo in ('sinpe','efectivo','tarjeta','transferencia','cheque'));

drop trigger if exists trg_pago_anterior on public.pagos;
drop function if exists public.pago_anterior();
