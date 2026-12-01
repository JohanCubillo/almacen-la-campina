// Almacén La Campiña · programa de escritorio · COMPU SERVIDOR (copia local)
//
// Si el administrador marcó esta compu en Datos del negocio → Compu servidor,
// el programa va guardando en una carpeta de la compu:
//   Comprobantes\AAAA\MM\        tiquetes, facturas y notas: XML firmado, respuesta de Hacienda y PDF
//   Comprobantes (pruebas)\…     lo mismo, de cuando se facturaba en pruebas
//   Recibidos\AAAA\MM\           facturas de proveedores: su XML, la respuesta del almacén y la de Hacienda
//   Respaldos\AAAA-MM-DD\        la base completa: una hoja CSV por tabla (Excel) + respaldo.json.gz
//   Fotos\productos\  Fotos\comprobantes\
//   LEAME.txt
// - Comprobantes y recibidos: al abrir y cada 10 minutos (solo lo nuevo o lo que cambió).
// - Base completa y fotos: una vez al día, después de las 5 p. m. o al abrir si el último día no se hizo.
// - Respaldos: se guardan los de los últimos 30 días y el del día 1 de cada mes (esos no se borran).
// La llave de la compu se guarda cifrada con Windows (safeStorage); la página del panel nunca la vuelve a ver.
const fs = require("fs");
const path = require("path");
const zlib = require("zlib");
const { safeStorage } = require("electron");

const DIEZ_MIN = 10 * 60e3;
const HORA_COMPLETA = 17;                 // a partir de las 5 p. m. se saca la copia completa del día
const DIAS_RESPALDOS = 30;

let conf = null, guardarConf = () => {}, avisar = () => {};
let corriendo = null, reloj = null;
const estado = { trabajando: false, ultimo: null, error: null, detalle: "" };

// ---------- utilidades ----------
const hoyCR = (d = new Date()) => new Intl.DateTimeFormat("en-CA", { timeZone: "America/Costa_Rica" }).format(d);
const horaCR = () => Number(new Intl.DateTimeFormat("en-US", { timeZone: "America/Costa_Rica", hour: "2-digit", hourCycle: "h23" }).format(new Date()));
const limpio = (s) => String(s ?? "").replace(/[<>:"/\\|?*\u0000-\u001f]/g, "_").replace(/[. ]+$/, "").slice(0, 120) || "_";

function dentro(rel) {
  const base = path.resolve(conf.copia.carpeta);
  const dest = path.resolve(base, rel);
  if (dest !== base && !dest.startsWith(base + path.sep)) throw new Error("Ruta fuera de la carpeta de la copia.");
  return dest;
}
// escribe sin dejar archivos a medias (primero a un temporal y después se renombra)
function escribir(rel, datos) {
  const dest = dentro(rel);
  fs.mkdirSync(path.dirname(dest), { recursive: true });
  const tmp = dest + ".tmp";
  fs.writeFileSync(tmp, datos);
  fs.renameSync(tmp, dest);
}
const existeIgual = (rel, bytes) => { try { return fs.statSync(dentro(rel)).size === bytes; } catch { return false; } };

function llave() {
  const c = conf.copia;
  if (!c?.llave) return null;
  try { return c.cifrada ? safeStorage.decryptString(Buffer.from(c.llave, "base64")) : c.llave; } catch { return null; }
}

async function pedir(cuerpo, intentos = 3) {
  const k = llave();
  if (!k) throw new Error("Falta la llave de esta compu: vuelva a marcarla en Datos del negocio → Compu servidor.");
  let ultimo;
  for (let i = 0; i < intentos; i++) {
    try {
      const r = await fetch(conf.copia.url, {
        method: "POST", headers: { "Content-Type": "application/json", "x-copia-llave": k },
        body: JSON.stringify(cuerpo), signal: AbortSignal.timeout(120e3)
      });
      const j = await r.json().catch(() => ({ ok: false, error: `La función respondió ${r.status}.` }));
      if (j.quitada) { conf.copia.activa = false; guardarConf(); }
      if (!j.ok) throw Object.assign(new Error(j.error || "Error de la función copia."), { definitivo: r.status < 500 });
      return j;
    } catch (e) {
      ultimo = e;
      if (e.definitivo) break;
      await new Promise((res) => setTimeout(res, 3000 * (i + 1)));
    }
  }
  throw ultimo;
}

// ---------- 1. comprobantes electrónicos y facturas recibidas ----------
const TIPOS = { "01": "Factura", "03": "Nota de credito", "04": "Tiquete", "08": "Factura de compra" };
async function comprobantes() {
  let n = 0;
  for (;;) {
    const j = await pedir({ accion: "comprobantes", desde: conf.copia.cursores.comprobantes || "1970-01-01T00:00:00Z", n: 25, pdf: true });
    for (const d of j.docs) {
      const mes = String(d.fecha_emision || d.updated_at).slice(0, 7).split("-");
      const carpeta = path.join(d.ambiente === "produccion" ? "Comprobantes" : "Comprobantes (pruebas)", mes[0], mes[1] || "00");
      const base = path.join(carpeta, limpio(`${String(d.fecha_emision).slice(0, 10)} ${TIPOS[d.tipo] || d.tipo} ${d.consecutivo}`));
      if (d.xml_firmado) escribir(base + ".xml", d.xml_firmado);
      if (d.respuesta_xml) escribir(base + " - respuesta Hacienda.xml", d.respuesta_xml);
      if (d.pdf) escribir(base + ".pdf", Buffer.from(d.pdf, "base64"));
      conf.copia.cursores.comprobantes = d.updated_at;
      n++;
    }
    guardarConf();
    if (!j.mas) break;
  }
  for (;;) {
    const j = await pedir({ accion: "recibidos", desde: conf.copia.cursores.recibidos || "1970-01-01T00:00:00Z", n: 25 });
    for (const d of j.docs) {
      const mes = String(d.fecha_emision || d.updated_at).slice(0, 7).split("-");
      const base = path.join("Recibidos", mes[0], mes[1] || "00", limpio(`${String(d.fecha_emision).slice(0, 10)} ${d.emisor_nombre || d.emisor_id} ${d.clave.slice(21, 41)}`));
      if (d.xml) escribir(base + ".xml", d.xml);
      if (d.xml_firmado) escribir(base + " - respuesta del almacen.xml", d.xml_firmado);
      if (d.respuesta_xml) escribir(base + " - respuesta Hacienda.xml", d.respuesta_xml);
      conf.copia.cursores.recibidos = d.updated_at;
      n++;
    }
    guardarConf();
    if (!j.mas) break;
  }
  return n;
}

// ---------- 2. la base completa ----------
const celda = (v) => {
  if (v === null || v === undefined) return "";
  let s = typeof v === "object" ? JSON.stringify(v) : String(v);
  if (/^[=+\-@\t\r]/.test(s)) s = "'" + s;                      // Excel no lo toma como fórmula
  return /[",\r\n;]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
};
function aCsv(filas) {
  if (!filas.length) return "﻿";
  const cols = [...new Set(filas.flatMap((f) => Object.keys(f)))];
  return "﻿" + [cols.map(celda).join(","), ...filas.map((f) => cols.map((c) => celda(f[c])).join(","))].join("\r\n");
}
async function completa() {
  const dia = hoyCR(), carpeta = path.join("Respaldos", dia);
  const { tablas: lista } = await pedir({ accion: "tablas" });
  const tablas = {};
  for (const t of lista) {
    estado.detalle = `Copiando ${t.replace(/_/g, " ")}…`; avisar();
    const filas = [];
    let falta = false;
    for (let desde = 0; ; desde += 1000) {
      const j = await pedir({ accion: "tabla", tabla: t, desde });
      filas.push(...j.filas);
      if (j.fin) { falta = !!j.falta; break; }
    }
    if (falta) continue;                                   // esa tabla no existe en esta base
    tablas[t] = filas;
    escribir(path.join(carpeta, "tablas", `${t}.csv`), aCsv(filas));
  }
  escribir(path.join(carpeta, "respaldo.json.gz"),
    zlib.gzipSync(JSON.stringify({ sistema: "Almacén La Campiña", formato: 1, fecha: new Date().toISOString(), tablas })));
  escribir(path.join(carpeta, "LEAME.txt"), [
    "RESPALDO DE ALMACÉN LA CAMPIÑA (copia local de la compu servidor)",
    `Fecha: ${dia}`, "",
    ...Object.entries(tablas).map(([t, f]) => `  ${t}: ${f.length} filas`), "",
    "- La carpeta \"tablas\" tiene cada tabla en CSV (se abre con Excel).",
    "- respaldo.json.gz tiene todo junto (comprimido): es para volver a cargar los datos si hace falta.",
    "- Los XML y PDF de los comprobantes están en la carpeta Comprobantes, no aquí.",
    "- Tiene nombres, teléfonos, cédulas y pagos de clientes: no lo comparta.",
  ].join("\r\n"));
  limpiarRespaldos();
  return Object.keys(tablas).length;
}
function limpiarRespaldos() {
  const dir = dentro("Respaldos");
  let dias = [];
  try { dias = fs.readdirSync(dir).filter((d) => /^\d{4}-\d{2}-\d{2}$/.test(d)).sort(); } catch { return; }
  const limite = hoyCR(new Date(Date.now() - DIAS_RESPALDOS * 864e5));
  for (const d of dias) {
    if (d >= limite || d.endsWith("-01")) continue;          // los del día 1 de cada mes se quedan
    try { fs.rmSync(path.join(dir, d), { recursive: true, force: true }); } catch { /* sigue */ }
  }
}

// ---------- 3. fotos (solo las que faltan o cambiaron) ----------
async function fotos() {
  let n = 0, malas = 0;
  for (const bucket of ["productos", "comprobantes"]) {
    for (let desde = 0; ; desde += 200) {
      const j = await pedir({ accion: "archivos", bucket, desde });
      for (const a of j.archivos) {
        const rel = path.join("Fotos", bucket, ...a.nombre.split("/").map(limpio));
        if (existeIgual(rel, a.bytes) || !a.url) continue;
        estado.detalle = `Copiando fotos de ${bucket}…`; avisar();
        try {
          const r = await fetch(a.url, { signal: AbortSignal.timeout(60e3) });
          if (!r.ok) { malas++; continue; }
          escribir(rel, Buffer.from(await r.arrayBuffer())); n++;
        } catch { malas++; }
      }
      if (j.fin) break;
    }
  }
  return { n, malas };
}

// ---------- la vuelta completa ----------
async function sincronizar({ forzarCompleta = false } = {}) {
  if (!conf.copia?.activa) return estadoPublico();
  if (corriendo) return corriendo;
  corriendo = (async () => {
    estado.trabajando = true; estado.error = null; estado.detalle = "Revisando comprobantes…"; avisar();
    const partes = [];
    try {
      fs.mkdirSync(conf.copia.carpeta, { recursive: true });
      const n = await comprobantes();
      if (n) partes.push(`${n} comprobantes o facturas de proveedores nuevos o actualizados`);
      const toca = forzarCompleta || conf.copia.ultimaCompleta !== hoyCR() && (horaCR() >= HORA_COMPLETA || (conf.copia.ultimaCompleta || "") < hoyCR(new Date(Date.now() - 864e5)));
      if (toca) {
        const t = await completa();
        const f = await fotos();
        conf.copia.ultimaCompleta = hoyCR();
        partes.push(`copia completa (${t} tablas, ${f.n} fotos nuevas${f.malas ? `, ${f.malas} fotos no se pudieron bajar` : ""})`);
      }
      estado.ultimo = new Date().toISOString();
      conf.copia.ultimo = estado.ultimo;
      guardarConf();
      const txt = partes.length ? `Al día: ${partes.join("; ")}.` : "Al día.";
      await pedir({ accion: "listo", estado: txt }, 1).catch(() => {});
      estado.detalle = txt;
    } catch (e) {
      estado.error = String(e?.message || e).slice(0, 300);
      estado.detalle = "";
      conf.copia.ultimoError = estado.error; guardarConf();
      await pedir({ accion: "listo", estado: "Error: " + estado.error }, 1).catch(() => {});
    } finally {
      estado.trabajando = false; corriendo = null; avisar();
    }
    return estadoPublico();
  })();
  return corriendo;
}

function estadoPublico() {
  const c = conf.copia || {};
  return {
    disponible: true, activa: !!c.activa, carpeta: c.carpeta || null, nombre: c.nombre || null, id: c.id || null,
    ultimo: c.ultimo || null, ultimaCompleta: c.ultimaCompleta || null,
    trabajando: estado.trabajando, detalle: estado.detalle, error: estado.error || (c.activa ? null : c.ultimoError || null)
  };
}

function leame() {
  escribir("LEAME.txt", [
    "COPIA LOCAL DE ALMACÉN LA CAMPIÑA (compu servidor)", "",
    "Esta carpeta la llena solo el programa La Campiña mientras está abierto:",
    "- Comprobantes: cada tiquete, factura y nota de crédito (XML firmado, respuesta de Hacienda y PDF), por año y mes.",
    "  Se revisa al abrir el programa y cada 10 minutos.",
    "- Recibidos: las facturas de los proveedores y lo que se les contestó.",
    "- Respaldos: la base completa una vez al día (después de las 5 p. m.): cada tabla en CSV para Excel y",
    "  respaldo.json.gz para volver a cargarla. Se guardan 30 días y el día 1 de cada mes.",
    "- Fotos: las de los productos y los comprobantes SINPE.", "",
    "No borre ni cambie archivos aquí: el programa los vuelve a poner. Hágale también una copia a una memoria USB de vez en cuando.",
    "Tiene datos de clientes: no la comparta.",
  ].join("\r\n"));
}

// ---------- lo que pide el panel ----------
function activar({ carpeta, llave: k, url, nombre, id }) {
  if (!carpeta || !path.isAbsolute(carpeta)) throw new Error("Escoja una carpeta.");
  if (!/^[0-9a-f]{64}$/.test(String(k || ""))) throw new Error("Llave no válida.");
  if (!/^https:\/\/[a-z0-9-]+\.supabase\.co\/functions\/v1\/copia$/.test(String(url || ""))) throw new Error("Dirección no válida.");
  const cifrar = safeStorage.isEncryptionAvailable();
  conf.copia = {
    activa: true, carpeta, url, nombre: String(nombre || "").slice(0, 60), id: Number(id) || null,
    llave: cifrar ? safeStorage.encryptString(k).toString("base64") : k, cifrada: cifrar,
    cursores: {}, ultimaCompleta: null, ultimo: null, ultimoError: null
  };
  fs.mkdirSync(carpeta, { recursive: true });
  for (const d of ["Comprobantes", "Recibidos", "Respaldos", path.join("Fotos", "productos"), path.join("Fotos", "comprobantes")]) fs.mkdirSync(path.join(carpeta, d), { recursive: true });
  leame();
  guardarConf();
  sincronizar({ forzarCompleta: true });
  return estadoPublico();
}
function desactivar() {
  if (conf.copia) { conf.copia.activa = false; conf.copia.llave = null; }
  guardarConf();
  return estadoPublico();
}

function iniciar(opciones) {
  conf = opciones.conf; guardarConf = opciones.guardar; avisar = opciones.avisar || (() => {});
  if (reloj) clearInterval(reloj);
  setTimeout(() => sincronizar(), 60e3);              // un minuto después de abrir
  reloj = setInterval(() => sincronizar(), DIEZ_MIN);
}

module.exports = { iniciar, activar, desactivar, sincronizar, estado: estadoPublico };
