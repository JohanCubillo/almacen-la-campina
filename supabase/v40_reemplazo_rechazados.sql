-- =====================================================================
-- ALMACÉN LA CAMPIÑA · v40 · REEMPLAZO DE COMPROBANTES RECHAZADOS
-- Corra este archivo DESPUÉS de v39_proveedores_ordenes.sql y publique la
-- función "facturar". Se puede correr las veces que quiera.
--
-- Un comprobante que Hacienda rechaza no tiene validez. Desde los cambios del
-- 1 de noviembre de 2026 a los anexos 4.4, el que lo sustituye lo cita en
-- InformacionReferencia: TipoDocIR 10 (comprobante rechazado por Hacienda) y
-- Código 16 (sustituye comprobante rechazado). Esta columna une cada
-- comprobante con el rechazado que reemplaza.
-- =====================================================================

alter table public.fe_documentos add column if not exists reemplaza_id bigint references public.fe_documentos(id) on delete set null;
create unique index if not exists fe_documentos_reemplaza on public.fe_documentos (reemplaza_id) where reemplaza_id is not null;

-- la vista que lee el panel lleva la columna nueva (al final, para no tocar las demás)
create or replace view public.v_fe_documentos with (security_invoker = true) as
  select id, pedido_id, tipo, ambiente, clave, consecutivo, fecha_emision, receptor, total, impuesto, estado, detalle,
         referencia_id, anulado, intentos, created_at, updated_at, situacion, parcial, entrada_id, reemplaza_id
    from public.fe_documentos;
grant select on public.v_fe_documentos to authenticated;
