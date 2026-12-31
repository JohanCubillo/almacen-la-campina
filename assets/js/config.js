// =====================================================
//  CONFIGURACIÓN — cambiá solo estos valores
//  Supabase > Project Settings > API Keys (Project URL + Publishable key)
//  ⚠️ NUNCA pongas aquí la secret / service_role key.
// =====================================================
window.APP_CONFIG = Object.freeze({
  SUPABASE_URL: "https://osuhkkojtwweepniwxtp.supabase.co",
  SUPABASE_ANON_KEY: "sb_publishable_RrfHmgCAMdJ3Lo9OmJJPQg_Fskjd_eQ",

  // Valores por defecto (se usan si Supabase no está configurado o no responde)
  NEGOCIO: "Almacén La Campiña",
  WHATSAPP: "50687365733",
  TELEFONO: "4711-8869",
  TELEFONO2: "",
  DIRECCION: "150 m noreste del cruce de Perdiz, Barrio San Marcos, Cariari de Pococí, Limón",
  HORARIO: "Consulte el horario por WhatsApp",
  FACEBOOK: "https://www.facebook.com/p/Almacen-Campina-100092324825394/",
  MAPA_QUERY: "Almacen La Campiña, 86JX+MGM, Cariari, Pococí, Costa Rica",
  BUCKET: "productos",
  // Los empleados entran con "usuario": por dentro su correo es usuario@DOMINIO_PERSONAL
  // (el mismo valor que en la función "usuarios" de Supabase).
  DOMINIO_PERSONAL: "usuarios.lacampina.local",
  ZONA_HORARIA: "America/Costa_Rica",

  // Quien da el sistema de facturación electrónica: sale con un código QR al final de la factura impresa.
  // ENLACE es lo que abre el QR (WhatsApp, página o perfil). Si queda vacío, no se imprime.
  PROVEEDOR: Object.freeze({
    NOMBRE: "Johan Cubillo",
    TEXTO: "Sistema de facturación electrónica",
    ENLACE: "https://github.com/JohanCubillo"
  })
});

// Cada llamada a Supabase tiene un tiempo límite. Cuando la compu dice que tiene red (el router está
// prendido) pero no llega a internet, el navegador puede quedarse esperando mucho rato: así no.
// Avisa "lc:red-ok" / "lc:red-falla" para que el panel pase solo a "sin internet" y vuelva.
window.fetchConTiempo = function (input, init = {}) {
  const url = String((input && input.url) || input), metodo = String(init.method || "GET").toUpperCase();
  const ms = /\/functions\/v1\//.test(url) ? 60000                        // facturar espera la respuesta de Hacienda
    : /\/storage\/v1\/object/.test(url) && metodo !== "GET" ? 60000        // subir fotos y comprobantes
    : /\/rest\/v1\/rpc\//.test(url) ? 30000                               // funciones de la base (importar, reportes)
    : metodo === "GET" ? 10000 : 15000;
  const ctl = new AbortController();
  let porTiempo = false;
  const t = setTimeout(() => { porTiempo = true; ctl.abort(); }, ms);
  if (init.signal) {
    if (init.signal.aborted) ctl.abort();
    else init.signal.addEventListener("abort", () => ctl.abort(), { once: true });
  }
  return fetch(input, { ...init, signal: ctl.signal })
    .then((r) => { dispatchEvent(new Event("lc:red-ok")); return r; })
    .catch((e) => {
      if (porTiempo || !(init.signal && init.signal.aborted)) dispatchEvent(new Event("lc:red-falla"));
      throw porTiempo ? new Error("timeout: no hubo respuesta de internet") : e;
    })
    .finally(() => clearTimeout(t));
};

window.db = (function () {
  const c = window.APP_CONFIG;
  if (!window.supabase || c.SUPABASE_URL.includes("TU-PROYECTO") || !/^https:\/\/[a-z0-9-]+\.supabase\.co$/.test(c.SUPABASE_URL)) return null;
  return window.supabase.createClient(c.SUPABASE_URL, c.SUPABASE_ANON_KEY, {
    auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: false },
    global: { fetch: window.fetchConTiempo }
  });
})();

// ---------- utilidades compartidas ----------
window.U = {
  esc(s) {
    return String(s ?? "").replace(/[&<>"']/g, (m) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[m]));
  },
  // Solo deja pasar enlaces http(s); cualquier otra cosa (javascript:, data:) se descarta
  safeUrl(u, fallback = "#") {
    try {
      const url = new URL(String(u), location.href);
      return url.protocol === "https:" || url.protocol === "http:" ? url.href : fallback;
    } catch { return fallback; }
  },
  soloDigitos(s) { return String(s ?? "").replace(/\D/g, ""); },
  fmtTel(n) {
    const d = String(n ?? "").replace(/\D/g, "").replace(/^506(?=\d{8}$)/, "");
    return d.length === 8 ? `${d.slice(0, 4)}-${d.slice(4)}` : String(n ?? "");
  },
  colones(n) {
    if (n === null || n === undefined || n === "") return null;
    return "₡" + Number(n).toLocaleString("es-CR", { maximumFractionDigits: 2 });
  },
  normalizarCodigo(c) { return String(c || "").toUpperCase().replace(/[^A-Z0-9]/g, "").slice(0, 12); },
  waLink(numero, msg) {
    const n = String(numero || window.APP_CONFIG.WHATSAPP).replace(/\D/g, "");
    return `https://wa.me/${n}${msg ? "?text=" + encodeURIComponent(msg) : ""}`;
  },
  abrir(url) { const w = window.open(url, "_blank"); if (w) w.opener = null; else location.href = url; },

  DIAS: ["Domingo", "Lunes", "Martes", "Miércoles", "Jueves", "Viernes", "Sábado"],
  // horario_semana: {"1":["07:00","17:00"], "0":null, ...}
  parseHorario(txt) {
    try {
      const h = JSON.parse(txt || "null");
      if (!h || typeof h !== "object") return null;
      const ok = /^([01]\d|2[0-3]):[0-5]\d$/;
      const out = {};
      for (let d = 0; d < 7; d++) {
        const v = h[d];
        out[d] = Array.isArray(v) && ok.test(v[0]) && ok.test(v[1]) ? [v[0], v[1]] : null;
      }
      return Object.values(out).some(Boolean) ? out : null;
    } catch { return null; }
  },
  hora12(hhmm) {
    const [h, m] = hhmm.split(":").map(Number);
    const p = h >= 12 ? "p. m." : "a. m.";
    return `${((h + 11) % 12) + 1}:${String(m).padStart(2, "0")} ${p}`;
  },
  ahoraCR() {
    const f = new Intl.DateTimeFormat("en-US", { timeZone: window.APP_CONFIG.ZONA_HORARIA, weekday: "short", hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
    const parts = Object.fromEntries(f.formatToParts(new Date()).map((p) => [p.type, p.value]));
    const dia = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"].indexOf(parts.weekday);
    return { dia, min: Number(parts.hour) * 60 + Number(parts.minute) };
  },

  // ---------- sin internet ----------
  // true si el error es por falta de conexión (no por un dato inválido)
  esErrorRed(e) {
    if (!navigator.onLine) return true;
    const m = String((e && (e.message || e.details)) || e || "");
    return /failed to fetch|networkerror|load failed|network request failed|fetch failed|internet disconnected|err_network|aborted|timeout/i.test(m);
  },
  // copia de la página para abrirla sin internet (sw.js)
  registrarCopia() {
    if (!("serviceWorker" in navigator)) return;
    if (location.protocol !== "https:" && location.hostname !== "localhost") return;
    navigator.serviceWorker.register("sw.js").catch(() => { /* sin copia, la página sigue igual */ });
  },
  // franja de aviso arriba de la página
  banda(txt, tipo = "sin", boton = null) {
    let el = document.getElementById("bandaRed");
    if (!el) {
      el = document.createElement("div");
      el.id = "bandaRed"; el.className = "banda-red"; el.setAttribute("role", "status");
      document.body.prepend(el);
    }
    el.hidden = !txt;
    el.dataset.tipo = tipo;
    el.replaceChildren();
    if (!txt) return;
    const sp = document.createElement("span"); sp.textContent = txt; el.append(sp);
    if (boton) {
      const b = document.createElement("button");
      b.type = "button"; b.className = "banda-red__btn"; b.textContent = boton.texto;
      b.addEventListener("click", boton.accion);
      el.append(b);
    }
  },

  // ---------- pedidos guardados en este aparato ----------
  pedidosLocales() {
    try {
      const l = JSON.parse(localStorage.getItem("lc_pedidos_v1") || "[]");
      return Array.isArray(l) ? l.filter((p) => p && /^LC[A-Z0-9]{5,8}$/.test(p.codigo) && typeof p.tel === "string").slice(0, 10) : [];
    } catch { return []; }
  },
  guardarPedidoLocal(codigo, tel) {
    try {
      const l = U.pedidosLocales().filter((p) => p.codigo !== codigo);
      l.unshift({ codigo, tel: String(tel).slice(0, 20), fecha: new Date().toISOString() });
      localStorage.setItem("lc_pedidos_v1", JSON.stringify(l.slice(0, 10)));
    } catch { /* sin almacenamiento */ }
  },

  // ---------- imágenes ----------
  // Fotos de productos: se suben en dos tamaños, "…__800.webp" (ficha)
  // y "…__400.webp" (listas). Las fotos viejas tienen un solo tamaño y se usan tal cual.
  fotoMini(url) { return String(url || "").replace(/__800\.(webp|jpg)(?=$|[?#])/, "__400.$1"); },
  // src de la versión chica + la grande de respaldo por si la chica no existe
  srcMini(url) {
    const m = U.fotoMini(url);
    return m === url ? `src="${U.esc(url)}"` : `src="${U.esc(m)}" data-full="${U.esc(url)}"`;
  },

  // Reescala y re-codifica (también elimina datos EXIF/GPS). Devuelve un Blob.
  // Comprobante: casi todo es letra, así que 1200 px en WebP se lee perfecto y pesa poco (≈60–120 KB).
  // Si el navegador no sabe hacer WebP (iPhone viejo), JPG un poco más comprimido.
  async achicarComprobante(file) {
    const w = await U.comprimirImagen(file, 1200, "image/webp", 0.75);
    if (w.type === "image/webp") return w;
    return U.comprimirImagen(file, 1200, "image/jpeg", 0.72);
  },

  // tipo del archivo aunque el teléfono no lo diga (pasa con fotos de iPhone o de la app Archivos)
  tipoArchivo(file) {
    if (file && file.type) return file.type;
    const ext = String(file?.name || "").split(".").pop().toLowerCase();
    return { jpg: "image/jpeg", jpeg: "image/jpeg", png: "image/png", webp: "image/webp", heic: "image/heic", heif: "image/heif", pdf: "application/pdf" }[ext] || "";
  },

  comprimirImagen(file, max = 1600, tipo = "image/jpeg", calidad = 0.85) {
    return new Promise((res, rej) => {
      const img = new Image(), src = URL.createObjectURL(file);
      img.onload = () => {
        const k = Math.min(1, max / Math.max(img.width, img.height));
        const cv = document.createElement("canvas");
        cv.width = Math.round(img.width * k); cv.height = Math.round(img.height * k);
        const ctx = cv.getContext("2d");
        ctx.fillStyle = "#fff"; ctx.fillRect(0, 0, cv.width, cv.height);
        ctx.drawImage(img, 0, 0, cv.width, cv.height);
        URL.revokeObjectURL(src);
        cv.toBlob((b) => (b ? res(b) : rej(new Error("No se pudo procesar la imagen."))), tipo, calidad);
      };
      img.onerror = () => { URL.revokeObjectURL(src); rej(new Error("El archivo no es una imagen válida.")); };
      img.src = src;
    });
  },

  // Sube el comprobante de un pedido (cliente sin cuenta): pide permiso, sube y avisa.
  // Devuelve el File listo para compartir por WhatsApp.
  async subirComprobanteCliente(codigo, tel, file, extra = {}) {
    if (!window.db) throw new Error("La tienda en línea no está conectada.");
    const tipo = U.tipoArchivo(file);
    const esPdf = tipo === "application/pdf";
    if (!esPdf && !/^image\//.test(tipo)) throw new Error("Adjunte una foto o un PDF del comprobante.");
    if (file.size > 20 * 1024 * 1024) throw new Error("El archivo es muy pesado.");
    let blob;
    try { blob = esPdf ? file : await U.achicarComprobante(file); }
    catch {
      throw new Error(/heic|heif/.test(tipo)
        ? "La foto está en formato HEIC del iPhone y no se pudo abrir. Envíe mejor una captura de pantalla del comprobante."
        : "No se pudo abrir la foto. Envíe una captura de pantalla del comprobante.");
    }
    if (blob.size > 5 * 1024 * 1024) throw new Error("El comprobante pesa más de 5 MB. Envíe una foto más liviana.");
    const ext = esPdf ? "pdf" : blob.type === "image/webp" ? "webp" : "jpg";

    const s = await db.rpc("solicitar_subida", { p_codigo: codigo, p_telefono: tel, p_ext: ext });
    if (s.error) throw new Error("No se pudo preparar la subida. Intente de nuevo.");
    if (!s.data?.ok) throw new Error(s.data?.error || "No se pudo preparar la subida.");

    const up = await db.storage.from("comprobantes").upload(s.data.ruta, blob, { contentType: esPdf ? "application/pdf" : blob.type, upsert: false });
    if (up.error) throw new Error("No se pudo subir el archivo. Revise su conexión e intente de nuevo.");

    const monto = Number(extra.monto) > 0 ? Number(extra.monto) : null;
    const r = await db.rpc("reportar_comprobante", {
      p_codigo: codigo, p_telefono: tel, p_ruta: s.data.ruta,
      p_monto: monto, p_referencia: extra.referencia || null, p_nota: extra.nota || null
    });
    if (r.error) throw new Error("El archivo se subió pero no se pudo registrar. Intente de nuevo.");
    if (!r.data?.ok) throw new Error(r.data?.error || "No se pudo registrar el comprobante.");
    return new File([blob], `comprobante-${codigo}.${ext}`, { type: blob.type || (esPdf ? "application/pdf" : "image/jpeg") });
  },

  // Compartir archivo + texto (abre el menú del celular; el cliente elige el chat del almacén)
  puedeCompartirArchivo(file) {
    try { return !!(file && navigator.canShare && navigator.canShare({ files: [file] })); } catch { return false; }
  },
  async compartir(file, texto) {
    try { await navigator.share({ files: [file], text: texto }); return true; }
    catch (e) { return e && e.name === "AbortError" ? false : null; }
  }
};

// Si la foto chica de una lista no existe (foto vieja o respaldo restaurado), se muestra la grande
document.addEventListener("error", (e) => {
  const i = e.target;
  if (!(i instanceof HTMLImageElement) || !i.dataset.full) return;
  const grande = i.dataset.full;
  delete i.dataset.full;
  i.src = grande;
}, true);
