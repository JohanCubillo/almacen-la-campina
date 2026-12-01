// =====================================================================
//  Función de Supabase "copia" — la compu servidor baja la copia local
//
//  La llama el programa de escritorio (escritorio/copia.js) de una compu que
//  el administrador autorizó en Datos del negocio → Compu servidor. No usa la
//  sesión de nadie: se identifica con su llave (cabecera x-copia-llave), que se
//  compara con la huella guardada en copia_equipos (v36).
//
//  Acciones (POST JSON):
//   { accion: "hola" }                                     → nombre de la compu y del negocio
//   { accion: "comprobantes", desde, n?, pdf? }           → comprobantes cambiados después de "desde"
//        (XML firmado, respuesta de Hacienda y, si pdf, el PDF en base64)
//   { accion: "recibidos", desde, n? }                     → facturas de proveedores cambiadas después de "desde"
//   { accion: "tablas" }                                   → la lista de tablas que se copian
//   { accion: "tabla", tabla, desde }                      → 1000 filas de una tabla (sin secretos)
//   { accion: "archivos", bucket, desde }                  → lista de archivos con enlaces de descarga (10 min)
//   { accion: "listo", estado }                            → anota cómo terminó la copia (lo ve el panel)
//
//  Se publica SIN verificar JWT (no hay sesión): --no-verify-jwt.
//  No necesita secretos: Supabase ya le da SUPABASE_URL y la llave de servicio.
// =====================================================================
import { createClient } from "@supabase/supabase-js";
import { pdfComprobante } from "../facturar/pdf.ts";

const URL_SB = Deno.env.get("SUPABASE_URL")!;
const LLAVE_SERVICIO = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || Deno.env.get("SUPABASE_SECRET_KEY")!;

// tablas que se copian y por qué columnas se ordenan (para ir por páginas sin saltarse filas)
// No van: pines (PIN cifrados), subidas_permitidas y consultas_fallidas (de un solo uso), copia_equipos (llaves).
const TABLAS: Record<string, string[]> = {
  categorias: ["id"], productos: ["id"], ajustes: ["clave"], avisos: ["id"], admins: ["user_id"],
  pedidos: ["id"], pedido_items: ["id"], pagos: ["id"], comprobantes_cliente: ["id"], facturas: ["id"], consultas: ["id"],
  clientes: ["id"], abonos: ["id"], caja_turnos: ["id"], caja_movimientos: ["id"],
  entradas: ["id"], entrada_items: ["id"], inventario_movimientos: ["id"], ajustes_inventario: ["id"], ajuste_items: ["id"],
  proveedores: ["id"], pagos_proveedor: ["id"], precios_movimientos: ["id"],
  fe_emisor: ["id"], fe_consecutivos: ["ambiente", "tipo", "sucursal", "terminal"], fe_documentos: ["id"], fe_recibidos: ["id"],
  fe_dispositivos: ["id"], fe_bloques: ["id"], fe_correos: ["id"],
  devoluciones: ["id"], devolucion_items: ["id"], proformas: ["id"], proforma_items: ["id"],
  config_cobro: ["id"], config_ventas: ["id"], archivos_borrados: ["ruta"], respaldos_nube: ["id"], auditoria: ["id"],
};
// en las tablas, los XML grandes van aparte (como archivos), no repetidos
const SIN_COLUMNAS: Record<string, string[]> = {
  fe_documentos: ["xml_firmado", "respuesta_xml"], fe_recibidos: ["xml", "xml_firmado", "respuesta_xml"],
};
const sinSecretos = (v: unknown): unknown => Array.isArray(v) ? v.map(sinSecretos)
  : v && typeof v === "object" ? Object.fromEntries(Object.entries(v as Record<string, unknown>)
      .filter(([k]) => !/token|secret|password|clave_api|llave|hash|^sal$|^pin$/i.test(k)).map(([k, x]) => [k, sinSecretos(x)]))
  : v;

const FECHA_RE = /^\d{4}-\d{2}-\d{2}T[\d:.]+(Z|[+-]\d{2}:?\d{2})?$/;
const corto = (e: unknown) => String((e as Error)?.message || e).replace(/\s+/g, " ").slice(0, 300);
function base64(b: Uint8Array) {
  let s = "";
  for (let i = 0; i < b.length; i += 0x8000) s += String.fromCharCode(...b.subarray(i, i + 0x8000));
  return btoa(s);
}
async function sha256(t: string) {
  const h = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(t)));
  return [...h].map((x) => x.toString(16).padStart(2, "0")).join("");
}

Deno.serve(async (req) => {
  const resp = (cuerpo: unknown, status = 200) =>
    new Response(JSON.stringify(cuerpo), { status, headers: { "Content-Type": "application/json; charset=utf-8" } });
  if (req.method !== "POST") return resp({ ok: false, error: "Use POST." }, 405);

  const llave = req.headers.get("x-copia-llave") || "";
  if (!/^[0-9a-f]{64}$/.test(llave)) return resp({ ok: false, error: "Falta la llave de la compu." }, 401);
  const db = createClient(URL_SB, LLAVE_SERVICIO, { auth: { persistSession: false } });
  const { data: equipo, error: eE } = await db.from("copia_equipos").select("id,nombre,activo").eq("llave_huella", await sha256(llave)).maybeSingle();
  if (eE) return resp({ ok: false, error: "No se pudo revisar la llave: " + corto(eE) }, 500);
  if (!equipo || !equipo.activo) return resp({ ok: false, error: "Esta compu ya no está autorizada para la copia. Vuelva a marcarla en Datos del negocio → Compu servidor.", quitada: true }, 403);

  let b: Record<string, unknown>;
  try { b = await req.json(); } catch { return resp({ ok: false, error: "Solicitud no válida." }, 400); }
  const accion = String(b.accion || "");
  const tocar = (estado?: string) => db.from("copia_equipos").update({ ultimo_contacto: new Date().toISOString(), ...(estado !== undefined ? { ultimo_estado: estado.slice(0, 300) } : {}) }).eq("id", equipo.id);

  try {
    if (accion === "hola") {
      await tocar();
      const { data: em } = await db.from("fe_emisor").select("nombre,nombre_comercial,identificacion,ambiente").eq("id", 1).maybeSingle();
      return resp({ ok: true, equipo: equipo.nombre, negocio: em?.nombre_comercial || em?.nombre || "Almacén La Campiña", ambiente: em?.ambiente || null });
    }

    if (accion === "listo") {
      await tocar(String(b.estado || "Copia al día."));
      return resp({ ok: true });
    }

    // comprobantes electrónicos (emitidos) y facturas de proveedores: lo que cambió después de "desde"
    if (accion === "comprobantes" || accion === "recibidos") {
      const desde = String(b.desde || "1970-01-01T00:00:00Z");
      if (!FECHA_RE.test(desde)) return resp({ ok: false, error: "Fecha no válida." }, 400);
      const n = Math.min(Math.max(Number(b.n) || 25, 1), 50);
      if (accion === "comprobantes") {
        const { data, error } = await db.from("fe_documentos")
          .select("id,tipo,ambiente,estado,clave,consecutivo,fecha_emision,total,datos,xml_firmado,respuesta_xml,updated_at")
          .gt("updated_at", desde).order("updated_at").order("id").limit(n);
        if (error) throw error;
        const docs = (data || []).map((d) => {
          let pdf: string | null = null;
          if (b.pdf && d.datos && d.estado === "aceptado") {
            try { pdf = base64(pdfComprobante({ tipo: d.tipo, datos: d.datos, ambiente: d.ambiente, estado: d.estado })); } catch { pdf = null; }
          }
          const { datos: _d, ...resto } = d;
          return { ...resto, pdf };
        });
        await tocar();
        return resp({ ok: true, docs, mas: docs.length === n });
      }
      const { data, error } = await db.from("fe_recibidos")
        .select("id,clave,tipo_doc,emisor_id,emisor_nombre,fecha_emision,total,estado,mensaje,ambiente,xml,xml_firmado,respuesta_xml,updated_at")
        .gt("updated_at", desde).order("updated_at").order("id").limit(n);
      if (error) throw error;
      await tocar();
      return resp({ ok: true, docs: data || [], mas: (data || []).length === n });
    }

    if (accion === "tablas") return resp({ ok: true, tablas: Object.keys(TABLAS) });

    if (accion === "tabla") {
      const t = String(b.tabla || ""), orden = TABLAS[t];
      if (!orden) return resp({ ok: false, error: "Tabla no válida." }, 400);
      const desde = Math.max(Number(b.desde) || 0, 0), P = 1000;
      let q = db.from(t).select("*");
      for (const c of orden) q = q.order(c);
      const { data, error } = await q.range(desde, desde + P - 1);
      if (error) {
        if (/does not exist|42P01|schema cache/i.test(corto(error) + (error as { code?: string }).code)) return resp({ ok: true, filas: [], fin: true, falta: true });
        throw error;
      }
      const quitar = SIN_COLUMNAS[t] || [];
      const filas = (data || []).map((f) => sinSecretos(Object.fromEntries(Object.entries(f).filter(([k]) => !quitar.includes(k)))));
      return resp({ ok: true, filas, fin: filas.length < P });
    }

    if (accion === "archivos") {
      const bucket = String(b.bucket || "");
      if (!["productos", "comprobantes"].includes(bucket)) return resp({ ok: false, error: "Bucket no válido." }, 400);
      const desde = Math.max(Number(b.desde) || 0, 0), P = 200;
      const { data, error } = await db.rpc("copia_lista_archivos", { p_bucket: bucket, p_desde: desde, p_cuantos: P });
      if (error) throw error;
      const lista = (data || []) as { nombre: string; bytes: number; cambiado: string }[];
      let enlaces: (string | null)[] = lista.map(() => null);
      if (lista.length) {
        const { data: u, error: eU } = await db.storage.from(bucket).createSignedUrls(lista.map((x) => x.nombre), 600);
        if (eU) throw eU;
        enlaces = (u || []).map((x) => (x && x.signedUrl) || null);
      }
      return resp({ ok: true, archivos: lista.map((x, i) => ({ ...x, url: enlaces[i] })), fin: lista.length < P });
    }

    return resp({ ok: false, error: "Acción no válida." }, 400);
  } catch (e) {
    console.error("copia:", e);
    return resp({ ok: false, error: "No se pudo completar: " + corto(e) }, 500);
  }
});
