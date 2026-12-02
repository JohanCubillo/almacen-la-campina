-- =====================================================================
-- ALMACÉN LA CAMPIÑA · v42 · CUÁNTO DURA LA SESIÓN SIN USO
-- Corra este archivo DESPUÉS de v41_interes_mora.sql. Se puede correr las
-- veces que quiera.
--
-- En Datos del negocio el administrador escoge después de cuántos minutos sin
-- tocar el panel se cierra la sesión (de 30 minutos a 12 horas). Viene en 4 horas.
-- =====================================================================

alter table public.ajustes drop constraint if exists ajuste_clave_valida;
alter table public.ajustes add constraint ajuste_clave_valida check (clave in (
  'telefono','whatsapp','telefono2','direccion','horario','horario_semana','facebook','aviso',
  'sinpe_numero','sinpe_titular','envio_activo','envio_zonas','envio_nota','condiciones_credito',
  'interes_mora_activo','interes_mora_pct','interes_mora_gracia','sesion_minutos'));
alter table public.ajustes drop constraint if exists ajuste_sesion;
alter table public.ajustes add constraint ajuste_sesion check (
  clave <> 'sesion_minutos' or valor in ('30','60','120','240','480','720'));
insert into public.ajustes (clave, valor) values ('sesion_minutos', '240') on conflict (clave) do nothing;
