// =====================================================
//  Estado de cuenta del banco → verificar pagos
//  Banco.leerMovimientos(filas): encuentra las columnas (fecha, crédito, referencia, detalle)
//    en lo que baja el banco (BN, BCR, BAC, Popular…) y devuelve los créditos.
//  Banco.emparejar(movs, pagos): junta cada pago por verificar con su crédito del banco.
//    "seguro": mismo monto y el n.º de comprobante o el teléfono aparece en el banco.
//    "probable": mismo monto, fecha cercana y no hay otro igual con qué confundirlo.
// =====================================================
(function () {
  const sinTildes = (s) => String(s ?? "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().trim();
  const COL = {
    fecha: /^fecha|fecha (de )?(mov|trans|oper|valor)/,
    credito: /credito|abono|deposito|entrada|ingreso/,
    debito: /debito|cargo|retiro|salida|egreso/,
    monto: /^(monto|importe|valor|cantidad)/,
    ref: /referencia|documento|comprobante|^n(o|um|umero|º|°)\.?\b|transacc|^ref/,
    desc: /descrip|detalle|concepto|movimiento|observ|glosa|nombre/,
  };

  // "₡1.234,56", "1,234.56", "1.500", "(2,000.00)", "-300" → número (negativo si es salida)
  function monto(v) {
    if (typeof v === "number") return v;
    let s = String(v ?? "").trim();
    if (!s) return null;
    const neg = /^\(.*\)$/.test(s) || /^-|-$/.test(s.replace(/[^\d.,()-]/g, ""));
    s = s.replace(/[^\d.,]/g, "");
    if (!/\d/.test(s)) return null;
    const uc = s.lastIndexOf(","), up = s.lastIndexOf(".");
    if (uc >= 0 && up >= 0) s = uc > up ? s.replace(/\./g, "").replace(",", ".") : s.replace(/,/g, "");
    else if (uc >= 0) s = (s.match(/,/g) || []).length > 1 || /,\d{3}$/.test(s) ? s.replace(/,/g, "") : s.replace(",", ".");
    else if (up >= 0 && ((s.match(/\./g) || []).length > 1 || /\.\d{3}$/.test(s))) s = s.replace(/\./g, "");
    const n = Number(s);
    return Number.isFinite(n) ? (neg ? -n : n) : null;
  }

  const MESES = { ene: 1, feb: 2, mar: 3, abr: 4, may: 5, jun: 6, jul: 7, ago: 8, set: 9, sep: 9, oct: 10, nov: 11, dic: 12,
    jan: 1, apr: 4, aug: 8, dec: 12 };
  const dos = (n) => String(n).padStart(2, "0");
  // → "AAAA-MM-DD" o null
  function fecha(v) {
    const s = sinTildes(v);
    if (!s) return null;
    let m;
    if ((m = s.match(/^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})/))) return `${m[1]}-${dos(m[2])}-${dos(m[3])}`;
    if ((m = s.match(/^(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})/))) { const a = m[3].length === 2 ? "20" + m[3] : m[3]; return `${a}-${dos(m[2])}-${dos(m[1])}`; }
    if ((m = s.match(/^(\d{1,2})[-/ .]([a-z]{3})[a-z]*[-/ .](\d{2,4})/)) && MESES[m[2]]) { const a = m[3].length === 2 ? "20" + m[3] : m[3]; return `${a}-${dos(MESES[m[2]])}-${dos(m[1])}`; }
    if ((m = s.match(/^(\d{5})(\.\d+)?$/))) {                  // número de serie de Excel
      const d = new Date(Date.UTC(1899, 11, 30) + Number(m[1]) * 864e5);
      return d.toISOString().slice(0, 10);
    }
    return null;
  }

  function leerMovimientos(filas) {
    const rows = (filas || []).map((f) => (Array.isArray(f) ? f : f.celdas) || []);
    let cab = -1, col = null;
    for (let i = 0; i < Math.min(rows.length, 60) && cab < 0; i++) {
      const c = rows[i].map(sinTildes), k = {};
      c.forEach((t, j) => {
        if (!t || t.length > 40) return;
        for (const [nom, re] of Object.entries(COL)) if (k[nom] == null && re.test(t)) { k[nom] = j; break; }
      });
      if (k.fecha != null && (k.credito != null || k.monto != null)) { cab = i; col = k; }
    }
    if (cab < 0) throw new Error("No encontré las columnas de fecha y de créditos (o monto). ¿Es el estado de cuenta que baja el banco?");
    const movs = [];
    for (let i = cab + 1; i < rows.length; i++) {
      const r = rows[i];
      const f = fecha(r[col.fecha]);
      if (!f) continue;                                        // totales, saldos, líneas en blanco
      let m = col.credito != null ? monto(r[col.credito]) : monto(r[col.monto]);
      if (col.credito == null && col.debito != null && monto(r[col.debito])) m = null;
      if (!(m > 0)) continue;                                  // solo lo que entró
      movs.push({
        fila: i + 1, fecha: f, monto: Math.round(m * 100) / 100,
        ref: col.ref != null ? String(r[col.ref] ?? "").trim() : "",
        detalle: col.desc != null ? String(r[col.desc] ?? "").trim() : "",
        texto: r.map((x) => String(x ?? "")).join(" "),
      });
    }
    if (!movs.length) throw new Error("El archivo no trae créditos (dinero que entró) que se puedan leer.");
    return { movs, columnas: col };
  }

  const digitos = (s) => String(s ?? "").replace(/\D/g, "");
  const diaCR = (iso) => { try { return new Date(iso).toLocaleDateString("en-CA", { timeZone: "America/Costa_Rica" }); } catch { return String(iso).slice(0, 10); } };
  const dias = (a, b) => Math.abs((new Date(a + "T12:00:00Z") - new Date(b + "T12:00:00Z")) / 864e5);

  function coincideRef(pago, mov) {
    const tokens = (mov.texto.match(/\d{4,}/g) || []);
    const ref = digitos(pago.referencia);
    if (ref.length >= 4 && tokens.some((t) => t === ref || (ref.length >= 6 && t.length >= 6 && (t.endsWith(ref) || ref.endsWith(t))))) return true;
    const tel = digitos(pago.telefono_origen).slice(-8);
    if (tel.length === 8 && digitos(mov.texto).includes(tel)) return true;
    return false;
  }

  function emparejar(movs, pagos, op = {}) {
    const ventana = op.dias ?? 3;
    const usados = new Set(), listos = new Set(), pares = [];
    const igual = (p, m) => Math.abs(Number(p.monto) - m.monto) < 0.005;
    // 1) seguros: mismo monto y comprobante o teléfono
    for (const p of pagos) {
      const c = movs.filter((m) => !usados.has(m) && igual(p, m) && coincideRef(p, m))
        .sort((a, b) => dias(a.fecha, diaCR(p.fecha)) - dias(b.fecha, diaCR(p.fecha)));
      if (c.length) { usados.add(c[0]); listos.add(p); pares.push({ pago: p, mov: c[0], nivel: "seguro" }); }
    }
    // 2) probables: mismo monto, fecha cercana y sin otro igual con qué confundirlo
    const cand = (p) => movs.filter((m) => !usados.has(m) && igual(p, m) && dias(m.fecha, diaCR(p.fecha)) <= ventana);
    for (const p of pagos) {
      if (listos.has(p)) continue;
      const c = cand(p);
      if (c.length !== 1) continue;
      const rivales = pagos.filter((q) => !listos.has(q) && q !== p && cand(q).includes(c[0]));
      if (rivales.length) continue;
      usados.add(c[0]); listos.add(p); pares.push({ pago: p, mov: c[0], nivel: "probable" });
    }
    return { pares, sinBanco: pagos.filter((p) => !listos.has(p)), sinSistema: movs.filter((m) => !usados.has(m)) };
  }

  window.Banco = { leerMovimientos, emparejar, monto, fecha };
})();
