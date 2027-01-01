// =====================================================================
//  Función "asistente": conector MCP para usar el panel desde Claude (o ChatGPT).
//
//  - Quien conecta entra con su usuario del panel (OAuth 2.1 de Supabase Auth + la
//    página oauth/consent.html del sitio). Cada llamada usa SU sesión: la base aplica
//    los mismos permisos que en el panel (ventas, crédito, quién cobra, PIN…).
//  - Facturar va en dos pasos: preparar_venta arma y revisa todo con los precios del
//    catálogo y devuelve un resumen con un código de confirmación; emitir_venta solo
//    acepta ese código (vence en 15 minutos y es de ese usuario). Así el asistente tiene
//    que mostrar el resumen y esperar el sí, y no puede cambiar montos por su cuenta.
//  - Transporte: MCP "Streamable HTTP" sin sesión, respuestas JSON.
//  Se publica SIN verificar JWT (la revisa esta función), para que el asistente pueda
//  descubrir cómo entrar antes de tener sesión.
// =====================================================================
import { createClient, type SupabaseClient } from "@supabase/supabase-js";

const URL_SB = Deno.env.get("SUPABASE_URL")!;
const LLAVE_PUBLICA = Deno.env.get("SUPABASE_ANON_KEY")!;
const SECRETO = Deno.env.get("ASISTENTE_SECRETO") || Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
const RECURSO = `${URL_SB}/functions/v1/asistente`;
const NEGOCIO = "Almacén La Campiña";
const TZ = "America/Costa_Rica";
const VERSIONES = ["2025-11-25", "2025-06-18", "2025-03-26"];
const MINUTOS_CONFIRMAR = 15;

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, content-type, accept, mcp-protocol-version, mcp-session-id, last-event-id",
  "Access-Control-Allow-Methods": "GET, POST, DELETE, OPTIONS",
  "Access-Control-Expose-Headers": "www-authenticate, mcp-session-id",
};
const json = (cuerpo: unknown, status = 200, extra: Record<string, string> = {}) =>
  new Response(JSON.stringify(cuerpo), { status, headers: { ...CORS, "Content-Type": "application/json", ...extra } });

// ---------------------------------------------------------------------
//  utilidades
// ---------------------------------------------------------------------
const colones = (n: number) => "₡" + Number(n || 0).toLocaleString("es-CR", { minimumFractionDigits: 0, maximumFractionDigits: 2 });
const r2 = (n: number) => Math.round(n * 100) / 100;
const hoyCR = () => new Intl.DateTimeFormat("en-CA", { timeZone: TZ }).format(new Date());
const norm = (s: unknown) => String(s ?? "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().trim();
class Aviso extends Error {}                                  // error para mostrarle al usuario tal cual
const b64u = (u8: Uint8Array) => btoa(String.fromCharCode(...u8)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const deB64u = (s: string) => Uint8Array.from(atob(s.replace(/-/g, "+").replace(/_/g, "/") + "===".slice((s.length + 3) % 4)), (c) => c.charCodeAt(0));

let llaveHmac: CryptoKey | null = null;
async function hmac(datos: string) {
  if (!SECRETO) throw new Error("Falta la llave interna de la función.");
  llaveHmac ??= await crypto.subtle.importKey("raw", new TextEncoder().encode("asistente-confirmacion:" + SECRETO), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return b64u(new Uint8Array(await crypto.subtle.sign("HMAC", llaveHmac, new TextEncoder().encode(datos))));
}
async function firmarVenta(venta: Record<string, unknown>) {
  const cuerpo = b64u(new TextEncoder().encode(JSON.stringify(venta)));
  return `${cuerpo}.${await hmac(cuerpo)}`;
}
async function abrirVenta(codigo: string, usuario: string) {
  const [cuerpo, firma] = String(codigo || "").trim().split(".");
  if (!cuerpo || !firma || firma !== await hmac(cuerpo)) throw new Aviso("Ese código de confirmación no es válido. Prepare la venta otra vez.");
  const v = JSON.parse(new TextDecoder().decode(deB64u(cuerpo)));
  if (v.usuario !== usuario) throw new Aviso("Esa venta la preparó otro usuario. Prepárela otra vez.");
  if (Date.now() > v.vence) throw new Aviso(`La confirmación venció (dura ${MINUTOS_CONFIRMAR} minutos). Prepare la venta otra vez.`);
  return v;
}
// uuid fijo para cada venta preparada: si emitir se llama dos veces, la venta no se duplica
async function uuidDe(texto: string) {
  const h = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(texto))).slice(0, 16);
  h[6] = (h[6] & 0x0f) | 0x40; h[8] = (h[8] & 0x3f) | 0x80;
  const x = [...h].map((b) => b.toString(16).padStart(2, "0")).join("");
  return `${x.slice(0, 8)}-${x.slice(8, 12)}-${x.slice(12, 16)}-${x.slice(16, 20)}-${x.slice(20)}`;
}
const errTxt = (e: unknown) => {
  const m = String((e as { message?: string })?.message || e || "").replace(/\s+/g, " ").trim();
  if (/jwt|token/i.test(m) && /expir|invalid/i.test(m)) return "La sesión venció: vuelva a conectar el panel.";
  return m.slice(0, 300) || "Algo falló.";
};

// ---------------------------------------------------------------------
//  datos del almacén (siempre con la sesión de quien conectó)
// ---------------------------------------------------------------------
type Prod = { id: number; nombre: string; codigo: string | null; precio: number | null; precio_oferta: number | null; oferta_hasta: string | null;
  existencia: number | null; unidad: string | null; activo: boolean; agotado: boolean | null; cabys: string | null };
const COLS_PROD = "id,nombre,codigo,precio,precio_oferta,oferta_hasta,existencia,unidad,activo,agotado,cabys";
const precioDe = (p: Prod) => p.precio == null ? null
  : p.precio_oferta != null && p.oferta_hasta && String(p.oferta_hasta) >= hoyCR() ? Math.min(Number(p.precio), Number(p.precio_oferta)) : Number(p.precio);

async function buscarProductos(db: SupabaseClient, texto: string, limite = 10) {
  const t = String(texto || "").trim();
  if (t.length < 2) throw new Aviso("Escriba al menos 2 letras del nombre o el código.");
  // por código exacto primero (lo que lee el lector), después por palabras del nombre
  const exacto = await db.from("productos").select(COLS_PROD).eq("activo", true).ilike("codigo", t.replace(/[%_]/g, "")).limit(5);
  if (exacto.error) throw exacto.error;
  let lista = (exacto.data || []) as Prod[];
  if (!lista.length) {
    const palabras = norm(t).split(/\s+/).filter((w) => w.length >= 2).slice(0, 5);
    let q = db.from("productos").select(COLS_PROD).eq("activo", true);
    for (const w of palabras) q = q.ilike("nombre", `%${w.replace(/[%_,()]/g, "")}%`);
    const r = await q.order("nombre").limit(Math.min(25, Math.max(1, limite)));
    if (r.error) throw r.error;
    lista = (r.data || []) as Prod[];
  }
  return lista.map((p) => ({
    producto_id: p.id, nombre: p.nombre, codigo: p.codigo, precio: precioDe(p), unidad: p.unidad,
    existencia: p.existencia, agotado: !!p.agotado || (p.existencia != null && Number(p.existencia) <= 0), tiene_cabys: !!p.cabys,
  }));
}

const METODOS = ["efectivo", "sinpe", "tarjeta", "transferencia", "cheque"];
const CON_REFERENCIA = ["sinpe", "transferencia", "cheque"];
const TIPOS_ID: Record<string, RegExp> = { fisica: /^[1-9][0-9]{8}$/, juridica: /^[0-9]{10}$/, dimex: /^[0-9]{11,12}$/, nite: /^[0-9]{10}$/ };

async function prepararVenta(db: SupabaseClient, usuario: string, a: Record<string, unknown>) {
  const comprobante = a.comprobante === "factura" ? "factura" : "tiquete";
  const renglones = Array.isArray(a.renglones) ? a.renglones as Record<string, unknown>[] : [];
  if (!renglones.length) throw new Aviso("La venta no tiene productos.");
  if (renglones.length > 50) throw new Aviso("Son demasiados renglones para una sola venta por aquí (máximo 50).");

  // productos del catálogo, con su precio de hoy
  const ids = renglones.map((r) => Number(r.producto_id)).filter((n) => n > 0);
  const codigos = renglones.filter((r) => !(Number(r.producto_id) > 0) && r.codigo).map((r) => String(r.codigo).trim());
  const prods: Prod[] = [];
  if (ids.length) { const r = await db.from("productos").select(COLS_PROD).in("id", ids); if (r.error) throw r.error; prods.push(...(r.data as Prod[])); }
  if (codigos.length) { const r = await db.from("productos").select(COLS_PROD).in("codigo", codigos); if (r.error) throw r.error; prods.push(...(r.data as Prod[])); }
  const items: { producto_id: number; descripcion: string; cantidad: number; precio_unit: number; subtotal: number }[] = [];
  const faltan: string[] = [];
  for (const r of renglones) {
    const p = prods.find((x) => Number(r.producto_id) > 0 ? x.id === Number(r.producto_id) : x.codigo === String(r.codigo || "").trim());
    const cant = Number(r.cantidad);
    if (!p) { faltan.push(`No encontré el producto ${r.producto_id ?? r.codigo}: búsquelo con buscar_productos.`); continue; }
    if (!p.activo) { faltan.push(`${p.nombre} no está a la venta.`); continue; }
    if (!(cant > 0) || cant > 100000) { faltan.push(`Revise la cantidad de ${p.nombre}.`); continue; }
    const precio = precioDe(p);
    if (precio == null || !(precio > 0)) { faltan.push(`${p.nombre} no tiene precio: póngaselo en el panel.`); continue; }
    if (!p.cabys) { faltan.push(`${p.nombre} no tiene CABYS: póngaselo en el panel (Productos › Poner CABYS).`); continue; }
    const ya = items.find((i) => i.producto_id === p.id);
    const total = (ya?.cantidad || 0) + cant;
    if (p.existencia != null && total > Number(p.existencia)) { faltan.push(`No hay suficiente ${p.nombre}: quedan ${Number(p.existencia)}.`); continue; }
    if (ya) { ya.cantidad = total; ya.subtotal = r2(ya.cantidad * ya.precio_unit); continue; }
    items.push({ producto_id: p.id, descripcion: (p.nombre + (p.unidad ? ` (${p.unidad})` : "")).slice(0, 120), cantidad: cant, precio_unit: precio, subtotal: r2(cant * precio) });
  }
  if (faltan.length) throw new Aviso(faltan.join("\n"));
  const total = r2(items.reduce((s, i) => s + i.subtotal, 0));

  // pago (de contado: por aquí no se fía ni se aparta)
  const pago = (a.pago || {}) as Record<string, unknown>;
  const metodo = String(pago.metodo || "").toLowerCase();
  if (!METODOS.includes(metodo)) throw new Aviso("¿Cómo pagó? efectivo, sinpe, tarjeta, transferencia o cheque. (Las ventas a crédito se hacen en el panel.)");
  const referencia = String(pago.referencia || "").replace(/\s+/g, "").toUpperCase();
  if (CON_REFERENCIA.includes(metodo) && !/^[0-9A-Z-]{4,40}$/.test(referencia)) throw new Aviso(`Para ${metodo === "sinpe" ? "SINPE Móvil" : metodo} hace falta el número de comprobante.`);

  // cliente y receptor de la factura
  const cliente = String(a.cliente_nombre || "").replace(/\s+/g, " ").trim().slice(0, 80);
  let receptor: Record<string, string> | null = null;
  if (comprobante === "factura") {
    const rc = (a.receptor || {}) as Record<string, unknown>;
    const tipo = String(rc.tipo_id || "").toLowerCase(), ced = String(rc.identificacion || "").replace(/\D/g, "");
    const nombre = String(rc.nombre || "").replace(/\s+/g, " ").trim().slice(0, 100), correo = String(rc.correo || "").trim().toLowerCase();
    if (!TIPOS_ID[tipo] || !TIPOS_ID[tipo].test(ced)) throw new Aviso("Para la factura hace falta la cédula del cliente y su tipo (fisica, juridica, dimex o nite). Use consultar_cedula.");
    if (nombre.length < 3) throw new Aviso("Para la factura hace falta el nombre del cliente como está en Hacienda.");
    if (correo && !/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(correo)) throw new Aviso("Revise el correo del cliente.");
    receptor = { tipo_id: tipo, identificacion: ced, nombre, correo };
  }
  const nombreCliente = cliente.length >= 2 ? cliente : receptor?.nombre || "Cliente de contado";
  const telefono = String(a.cliente_telefono || "").trim();
  if (telefono && !/^[0-9 +()-]{8,20}$/.test(telefono)) throw new Aviso("Revise el teléfono del cliente.");

  const venta = { usuario, vence: Date.now() + MINUTOS_CONFIRMAR * 60000, n: crypto.randomUUID(), comprobante, cliente: nombreCliente, telefono: telefono || null,
    receptor, items, total, pago: { metodo, monto: total, referencia: referencia || null, visto: !!pago.ya_verificado || !CON_REFERENCIA.includes(metodo) },
    nota: String(a.nota || "").trim().slice(0, 200) || null };
  const resumen = [
    `${comprobante === "factura" ? "Factura electrónica" : "Tiquete electrónico"} · contado · ${metodo === "sinpe" ? "SINPE Móvil" : metodo}${referencia ? ` (comp. ${referencia})` : ""}`,
    `Cliente: ${nombreCliente}${receptor ? ` · ${receptor.tipo_id} ${receptor.identificacion}${receptor.correo ? ` · ${receptor.correo}` : ""}` : ""}`,
    ...items.map((i) => `• ${i.cantidad} × ${i.descripcion} a ${colones(i.precio_unit)} = ${colones(i.subtotal)}`),
    `Total (IVA incluido): ${colones(total)}`,
  ].join("\n");
  return { resumen, total, renglones: items, comprobante, confirmacion: await firmarVenta(venta),
    instruccion: "Muéstrele este resumen al usuario y pregúntele si lo emite. Llame a emitir_venta con el código de confirmación SOLO después de que diga que sí." };
}

async function emitirVenta(db: SupabaseClient, token: string, usuario: string, codigo: string) {
  const v = await abrirVenta(codigo, usuario);
  const pid = await uuidDe(codigo);
  // 1) la venta (con la misma función del panel; si ya se había guardado, no se repite)
  const venta: Record<string, unknown> = { cliente_nombre: v.cliente, cliente_telefono: v.telefono, nota: [v.nota, "Hecha desde el asistente"].filter(Boolean).join(" · "),
    fecha: new Date().toISOString(), items: v.items.map(({ subtotal: _s, ...i }: Record<string, unknown>) => i), pagos: [] };
  if (v.receptor) venta.factura = v.receptor;
  const rv = await db.rpc("registrar_venta_sin_internet", { p_id: pid, p_venta: venta });
  if (rv.error) throw rv.error;
  const pedido = Number(rv.data.id), codigoVenta = String(rv.data.codigo || pedido);
  // 2) el pago (con las reglas de la base: quién cobra, PIN, comprobante repetido)
  const yaPago = await db.from("pagos").select("id").eq("pedido_id", pedido).eq("anulado", false).limit(1);
  if (!yaPago.data?.length) {
    const rp = await db.from("pagos").insert({ pedido_id: pedido, metodo: v.pago.metodo, monto: v.pago.monto, referencia: v.pago.referencia, verificado: !!v.pago.visto,
      nota: "Cobrado desde el asistente" });
    if (rp.error) {
      const m = errTxt(rp.error);
      return { ok: false, venta: codigoVenta, mensaje: `La venta ${codigoVenta} quedó guardada, pero el cobro no se pudo anotar: ${m}` +
        (/pin/i.test(m) ? " (su usuario pide PIN al cobrar: cóbrela en el panel)." : /cobr|caja|administrador/i.test(m) ? " Cóbrela en el panel." : "") };
    }
  }
  // 3) el comprobante (con la misma función del panel)
  const r = await fetch(`${URL_SB}/functions/v1/facturar`, {
    method: "POST", headers: { Authorization: `Bearer ${token}`, apikey: LLAVE_PUBLICA, "Content-Type": "application/json" },
    body: JSON.stringify({ accion: "emitir", pedido_id: pedido, tipo: v.comprobante === "factura" ? "01" : "04" }),
  });
  const fe = await r.json().catch(() => ({})) as Record<string, unknown>;
  if (!r.ok || !fe.ok) return { ok: false, venta: codigoVenta, mensaje: `La venta ${codigoVenta} quedó guardada y cobrada, pero el comprobante no salió: ${String(fe.error || r.status)}. Se puede emitir desde el panel.` };
  const doc = (fe.documento || fe.doc || fe) as Record<string, unknown>;
  const estado = String(doc.estado || "");
  const ESTADOS: Record<string, string> = { aceptado: "aceptado por Hacienda", rechazado: "RECHAZADO por Hacienda", enviado: "enviado a Hacienda (falta la respuesta)",
    procesando: "Hacienda lo está revisando", firmado: "firmado, se envía a Hacienda en un momento", error: "con error" };
  return { ok: estado !== "rechazado", venta: codigoVenta, total: v.total, comprobante: v.comprobante, clave: doc.clave || null, consecutivo: doc.consecutivo || null,
    estado_hacienda: ESTADOS[estado] || estado || "enviado", detalle: estado === "rechazado" ? doc.detalle || null : undefined,
    pago: v.pago.visto ? "cobrado" : "cobrado, falta verificar el SINPE en el banco",
    mensaje: `${v.comprobante === "factura" ? "Factura" : "Tiquete"} de la venta ${codigoVenta} por ${colones(v.total)}: ${ESTADOS[estado] || estado || "enviado"}.` +
      (v.receptor?.correo && estado === "aceptado" ? ` Se le manda al correo ${v.receptor.correo}.` : "") };
}

async function ventasDelDia(db: SupabaseClient, fecha?: string) {
  const dia = /^\d{4}-\d{2}-\d{2}$/.test(String(fecha || "")) ? String(fecha) : hoyCR();
  const ini = new Date(`${dia}T00:00:00-06:00`).toISOString(), fin = new Date(new Date(`${dia}T00:00:00-06:00`).getTime() + 864e5).toISOString();
  const [v, p] = await Promise.all([
    db.from("pedidos").select("id,codigo,total,estado,credito,cliente_nombre").gte("created_at", ini).lt("created_at", fin).neq("estado", "anulada").limit(2000),
    db.from("pagos").select("metodo,monto,verificado").gte("fecha", ini).lt("fecha", fin).eq("anulado", false).limit(5000),
  ]);
  if (v.error) throw v.error;
  if (p.error) throw p.error;
  const porMetodo: Record<string, number> = {};
  for (const g of p.data || []) porMetodo[g.metodo] = r2((porMetodo[g.metodo] || 0) + Number(g.monto));
  const ventas = v.data || [];
  return { dia, ventas: ventas.length, total_vendido: r2(ventas.reduce((s, x) => s + Number(x.total), 0)),
    a_credito: r2(ventas.filter((x) => x.credito).reduce((s, x) => s + Number(x.total), 0)), cobrado_por_medio: porMetodo,
    sinpe_sin_verificar: r2((p.data || []).filter((g) => !g.verificado).reduce((s, g) => s + Number(g.monto), 0)) };
}

async function clientesCredito(db: SupabaseClient, texto?: string) {
  let q = db.from("v_clientes_credito").select("id,nombre,telefono,identificacion,saldo,vencido,vence_primero,limite,disponible,activo").eq("activo", true);
  const t = String(texto || "").trim();
  if (t) {
    const d = t.replace(/\D/g, "");
    q = d.length >= 4 ? q.or(`identificacion.ilike.%${d}%,telefono.ilike.%${d}%`) : q.ilike("nombre", `%${t.replace(/[%_,()]/g, "")}%`);
  } else q = q.gt("saldo", 0);
  const r = await q.order("vencido", { ascending: false }).order("saldo", { ascending: false }).limit(t ? 10 : 30);
  if (r.error) throw r.error;
  const lista = r.data || [];
  return { clientes: lista, total_por_cobrar: t ? undefined : r2(lista.reduce((s, c) => s + Number(c.saldo), 0)),
    total_vencido: t ? undefined : r2(lista.reduce((s, c) => s + Number(c.vencido), 0)) };
}

async function consultarCedula(token: string, identificacion: string) {
  const r = await fetch(`${URL_SB}/functions/v1/facturar`, {
    method: "POST", headers: { Authorization: `Bearer ${token}`, apikey: LLAVE_PUBLICA, "Content-Type": "application/json" },
    body: JSON.stringify({ accion: "contribuyente", identificacion }),
  });
  const j = await r.json().catch(() => ({})) as Record<string, unknown>;
  if (!j.ok) throw new Aviso(String(j.error || "No se pudo consultar a Hacienda."));
  if (!j.encontrado) return { encontrado: false, mensaje: "Hacienda no tiene esa cédula inscrita. Revise el número." };
  return { encontrado: true, nombre: j.nombre, tipo_id: j.tipo_id, moroso: j.moroso, omiso: j.omiso, estado: j.estado };
}

// ---------------------------------------------------------------------
//  herramientas MCP
// ---------------------------------------------------------------------
const HERRAMIENTAS = [
  { name: "buscar_productos", title: "Buscar productos",
    description: `Busca productos del catálogo de ${NEGOCIO} por nombre o código de barras. Devuelve producto_id, precio de hoy (con oferta si hay, IVA incluido), existencia y si tiene CABYS.`,
    inputSchema: { type: "object", properties: { texto: { type: "string", description: "Palabras del nombre o el código" }, limite: { type: "integer", minimum: 1, maximum: 25 } }, required: ["texto"] },
    annotations: { readOnlyHint: true } },
  { name: "consultar_cedula", title: "Consultar cédula en Hacienda",
    description: "Busca en Hacienda el nombre y el tipo de identificación (fisica, juridica, dimex, nite) de una cédula, para hacerle factura electrónica.",
    inputSchema: { type: "object", properties: { identificacion: { type: "string", description: "Cédula, solo números" } }, required: ["identificacion"] },
    annotations: { readOnlyHint: true, openWorldHint: true } },
  { name: "preparar_venta", title: "Preparar venta (no emite nada)",
    description: "Arma una venta de contado con los precios del catálogo y revisa todo (existencias, CABYS, datos de la factura) SIN guardar ni emitir. Devuelve un resumen y un código de confirmación. " +
      "Antes de emitir, SIEMPRE muéstrele el resumen al usuario y espere que diga que sí. Las ventas a crédito, apartados, descuentos y exoneraciones se hacen en el panel.",
    inputSchema: { type: "object", properties: {
      comprobante: { type: "string", enum: ["tiquete", "factura"], description: "factura si el cliente da cédula; tiquete si no" },
      cliente_nombre: { type: "string" }, cliente_telefono: { type: "string" },
      receptor: { type: "object", description: "Solo para factura", properties: {
        tipo_id: { type: "string", enum: ["fisica", "juridica", "dimex", "nite"] }, identificacion: { type: "string" }, nombre: { type: "string" }, correo: { type: "string" } } },
      renglones: { type: "array", minItems: 1, items: { type: "object", properties: { producto_id: { type: "integer" }, codigo: { type: "string" }, cantidad: { type: "number", exclusiveMinimum: 0 } }, required: ["cantidad"] } },
      pago: { type: "object", properties: {
        metodo: { type: "string", enum: METODOS }, referencia: { type: "string", description: "N.º de comprobante (obligatorio para sinpe, transferencia y cheque)" },
        ya_verificado: { type: "boolean", description: "true solo si el usuario dice que ya lo vio en el banco" } }, required: ["metodo"] },
      nota: { type: "string" } }, required: ["comprobante", "renglones", "pago"] },
    annotations: { readOnlyHint: true } },
  { name: "emitir_venta", title: "Emitir venta preparada",
    description: "Guarda la venta preparada, anota el cobro y emite el tiquete o la factura electrónica ante Hacienda. Solo con el código de confirmación de preparar_venta y DESPUÉS de que el usuario aprobó el resumen. Vence en 15 minutos.",
    inputSchema: { type: "object", properties: { confirmacion: { type: "string" } }, required: ["confirmacion"] },
    annotations: { readOnlyHint: false, destructiveHint: true, idempotentHint: true, openWorldHint: true } },
  { name: "ventas_del_dia", title: "Ventas del día",
    description: "Cuánto se vendió en un día (hoy si no se dice), cuánto a crédito, lo cobrado por cada medio de pago y los SINPE sin verificar.",
    inputSchema: { type: "object", properties: { fecha: { type: "string", description: "AAAA-MM-DD" } } }, annotations: { readOnlyHint: true } },
  { name: "clientes_credito", title: "Clientes de crédito",
    description: "Saldo, vencido y próximo vencimiento de los clientes de crédito. Sin texto: los que deben, con el total por cobrar. Con texto: busca por nombre, cédula o teléfono.",
    inputSchema: { type: "object", properties: { texto: { type: "string" } } }, annotations: { readOnlyHint: true } },
];

async function llamar(nombre: string, a: Record<string, unknown>, ctx: { db: SupabaseClient; token: string; usuario: string }) {
  switch (nombre) {
    case "buscar_productos": return { productos: await buscarProductos(ctx.db, String(a.texto || ""), Number(a.limite) || 10) };
    case "consultar_cedula": return await consultarCedula(ctx.token, String(a.identificacion || ""));
    case "preparar_venta": return await prepararVenta(ctx.db, ctx.usuario, a);
    case "emitir_venta": return await emitirVenta(ctx.db, ctx.token, ctx.usuario, String(a.confirmacion || ""));
    case "ventas_del_dia": return await ventasDelDia(ctx.db, a.fecha ? String(a.fecha) : undefined);
    case "clientes_credito": return await clientesCredito(ctx.db, a.texto ? String(a.texto) : undefined);
    default: throw new Aviso(`No existe la herramienta ${nombre}.`);
  }
}

// ---------------------------------------------------------------------
//  servidor
// ---------------------------------------------------------------------
const METADATOS = { resource: RECURSO, authorization_servers: [`${URL_SB}/auth/v1`], bearer_methods_supported: ["header"],
  resource_name: `Panel de ${NEGOCIO}`, resource_documentation: "https://xn--lacampiacr-z9a.com/" };
const sinSesion = (msg = "Conecte el panel: entre con su usuario.") => json({ error: "unauthorized", error_description: msg }, 401,
  { "WWW-Authenticate": `Bearer resource_metadata="${RECURSO}/oauth-protected-resource"` });

Deno.serve(async (req) => {
  const url = new URL(req.url);
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
  // dónde entrar (el asistente lo pide antes de tener sesión)
  if (req.method === "GET" && /\/(\.well-known\/)?oauth-protected-resource(\/.*)?$/.test(url.pathname)) return json(METADATOS);
  if (req.method === "GET" || req.method === "DELETE") return json({ error: "Use POST (MCP Streamable HTTP)." }, 405, { Allow: "POST" });
  if (req.method !== "POST") return json({ error: "Método no permitido." }, 405);

  // ¿quién es? (el token que entregó Supabase Auth al conectar)
  const token = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "").trim();
  if (!token) return sinSesion();
  const db = createClient(URL_SB, LLAVE_PUBLICA, { global: { headers: { Authorization: `Bearer ${token}` } }, auth: { persistSession: false, autoRefreshToken: false } });
  const { data: u, error: eU } = await db.auth.getUser(token);
  if (eU || !u?.user) return sinSesion("La sesión venció o no es válida: vuelva a conectar.");

  let m: Record<string, unknown>;
  try { m = await req.json(); } catch { return json({ jsonrpc: "2.0", id: null, error: { code: -32700, message: "JSON no válido." } }, 400); }
  if (Array.isArray(m)) return json({ jsonrpc: "2.0", id: null, error: { code: -32600, message: "Mande un mensaje a la vez." } }, 400);
  const id = m.id ?? null, metodo = String(m.method || "");
  const ok = (result: unknown) => json({ jsonrpc: "2.0", id, result });
  const mal = (code: number, message: string) => json({ jsonrpc: "2.0", id, error: { code, message } });
  if (m.id === undefined) return new Response(null, { status: 202, headers: CORS });     // notificaciones y respuestas

  if (metodo === "initialize") {
    const pide = String((m.params as Record<string, unknown>)?.protocolVersion || "");
    return ok({ protocolVersion: VERSIONES.includes(pide) ? pide : VERSIONES[0], capabilities: { tools: { listChanged: false } },
      serverInfo: { name: "la-campina", title: `Panel de ${NEGOCIO}`, version: "1.0.0" },
      instructions: `Herramientas del panel de ${NEGOCIO} (Costa Rica, colones, precios con IVA incluido). Para facturar: buscar_productos → (consultar_cedula si es factura) → preparar_venta → ` +
        "mostrar el resumen y esperar el sí del usuario → emitir_venta. Nunca emita sin que el usuario apruebe el resumen de esa venta." });
  }
  if (metodo === "ping") return ok({});
  if (metodo === "tools/list") return ok({ tools: HERRAMIENTAS });
  if (metodo === "tools/call") {
    const p = (m.params || {}) as Record<string, unknown>;
    try {
      const res = await llamar(String(p.name || ""), (p.arguments || {}) as Record<string, unknown>, { db, token, usuario: u.user.id });
      const texto = typeof (res as Record<string, unknown>).resumen === "string" ? `${(res as Record<string, unknown>).resumen}\n\n${JSON.stringify(res)}`
        : typeof (res as Record<string, unknown>).mensaje === "string" ? `${(res as Record<string, unknown>).mensaje}\n\n${JSON.stringify(res)}` : JSON.stringify(res);
      return ok({ content: [{ type: "text", text: texto }], structuredContent: res, isError: (res as Record<string, unknown>).ok === false });
    } catch (e) {
      const texto = e instanceof Aviso ? e.message : errTxt(e);
      return ok({ content: [{ type: "text", text: texto }], isError: true });
    }
  }
  return mal(-32601, `Método no soportado: ${metodo}`);
});
