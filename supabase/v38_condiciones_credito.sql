-- =====================================================================
-- ALMACÉN LA CAMPIÑA · v38 · CONDICIONES DE LAS VENTAS A CRÉDITO
-- Corra este archivo DESPUÉS de v37_sin_abonado_moriah.sql. Se puede
-- correr las veces que quiera.
--
-- Agrega en Datos del negocio el texto "Condiciones de las ventas a
-- crédito" (hasta 2000 letras). Sale en el recibo impreso y en el PDF de
-- la factura electrónica de las ventas a crédito, junto con las líneas para
-- Nombre, Firma y N.º de cédula de quien recibe.
-- El PDF guarda el texto que había el día de la factura: si después se
-- cambia, las facturas viejas no cambian.
-- =====================================================================

alter table public.ajustes drop constraint if exists ajuste_clave_valida;
alter table public.ajustes add constraint ajuste_clave_valida check (clave in (
  'telefono','whatsapp','telefono2','direccion','horario','horario_semana','facebook','aviso',
  'sinpe_numero','sinpe_titular','envio_activo','envio_zonas','envio_nota','condiciones_credito'));

alter table public.ajustes drop constraint if exists ajuste_largo;
alter table public.ajustes add constraint ajuste_largo check (char_length(valor) <=
  case when clave = 'envio_zonas' then 4000 when clave = 'condiciones_credito' then 2000 else 1000 end);

-- la fila vacía le dice al panel que la base ya acepta las condiciones
insert into public.ajustes (clave, valor) values ('condiciones_credito', '') on conflict (clave) do nothing;
