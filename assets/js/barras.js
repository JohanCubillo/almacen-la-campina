// =====================================================
//  Código de barras Code 128 (sin librerías, funciona sin internet)
//  Barras.svg("7441234567890") → "<svg …>" o null si el código trae caracteres que no se pueden poner.
//  Solo números (4 o más): subconjunto C, más corto. Lo demás: subconjunto B (letras, números y signos).
// =====================================================
(function () {
  const P = ("212222 222122 222221 121223 121322 131222 122213 122312 132212 221213 221312 231212 112232 122132 122231 113222 " +
    "123122 123221 223211 221132 221231 213212 223112 312131 311222 321122 321221 312212 322112 322211 212123 212321 232121 " +
    "111323 131123 131321 112313 132113 132311 211313 231113 231311 112133 112331 132131 113123 113321 133121 313121 211331 " +
    "231131 213113 213311 213131 311123 311321 331121 312113 312311 332111 314111 221411 431111 111224 111422 121124 121421 " +
    "141122 141221 112214 112412 122114 122411 142112 142211 241211 221114 413111 241112 134111 111242 121142 121241 114212 " +
    "124112 124211 411212 421112 421211 212141 214121 412121 111143 111341 131141 114113 114311 411113 411311 113141 114131 " +
    "311141 411131 211412 211214 211232 2331112").split(" ");
  const START_B = 104, START_C = 105;

  function valores(texto) {
    const t = String(texto ?? "").trim();
    if (!t || t.length > 40) return null;
    if (/^\d+$/.test(t) && t.length >= 4) {               // pares de números; si sobra uno, se pasa a B para el último
      const v = [START_C], par = t.length - (t.length % 2);
      for (let i = 0; i < par; i += 2) v.push(Number(t.slice(i, i + 2)));
      if (par < t.length) v.push(100, t.charCodeAt(par) - 32);
      return v;
    }
    if (!/^[\x20-\x7e]+$/.test(t)) return null;
    return [START_B, ...[...t].map((c) => c.charCodeAt(0) - 32)];
  }

  function svg(texto, op = {}) {
    const v = valores(texto);
    if (!v) return null;
    const suma = v.reduce((a, x, i) => a + x * (i || 1), 0) % 103;
    const anchos = [...v, suma, 106].map((x) => P[x]).join("");
    const margen = 10, alto = op.alto ?? 40;
    let x = margen, d = "";
    [...anchos].forEach((w, i) => { const n = Number(w); if (i % 2 === 0) d += `M${x} 0h${n}v${alto}h-${n}z`; x += n; });
    const total = x + margen;
    return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${total} ${alto}" preserveAspectRatio="none" shape-rendering="crispEdges"${op.clase ? ` class="${op.clase}"` : ""}>` +
      `<rect width="${total}" height="${alto}" fill="#fff"/><path d="${d}" fill="#000"/></svg>`;
  }

  window.Barras = { svg, valido: (t) => !!valores(t) };
})();
