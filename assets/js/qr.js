// =====================================================
//  Código QR (sin librerías, funciona sin internet)
//  Modo byte (UTF-8), corrección de errores nivel M, versiones 1 a 10 (hasta 213 bytes).
//  QR.svg(texto) → "<svg …>" en negro sobre blanco, con su margen.
// =====================================================
(function () {
  // por versión: [palabras de corrección por bloque, [bloques, datos por bloque], [bloques, datos por bloque]?]
  const NIVEL_M = [null,
    [10, [1, 16]], [16, [1, 28]], [26, [1, 44]], [18, [2, 32]], [24, [2, 43]],
    [16, [4, 27]], [18, [4, 31]], [22, [2, 38], [2, 39]], [22, [3, 36], [2, 37]], [26, [4, 43], [1, 44]]];
  const ALINEAR = [null, [], [6, 18], [6, 22], [6, 26], [6, 30], [6, 34], [6, 22, 38], [6, 24, 42], [6, 26, 46], [6, 28, 50]];

  // aritmética en GF(256) con el polinomio 0x11D
  const EXP = new Array(512), LOG = new Array(256);
  for (let i = 0, x = 1; i < 255; i++) { EXP[i] = x; LOG[x] = i; x <<= 1; if (x & 0x100) x ^= 0x11d; }
  for (let i = 255; i < 512; i++) EXP[i] = EXP[i - 255];
  const mul = (a, b) => (a && b ? EXP[LOG[a] + LOG[b]] : 0);

  function correccion(datos, n) {
    let gen = [1];                                     // (x - α^0)(x - α^1)…(x - α^(n-1))
    for (let i = 0; i < n; i++) {
      const sig = new Array(gen.length + 1).fill(0);
      for (let j = 0; j < gen.length; j++) { sig[j] ^= gen[j]; sig[j + 1] ^= mul(gen[j], EXP[i]); }
      gen = sig;
    }
    const resto = datos.concat(new Array(n).fill(0));
    for (let i = 0; i < datos.length; i++) {
      const c = resto[i];
      if (c) for (let j = 1; j < gen.length; j++) resto[i + j] ^= mul(gen[j], c);
    }
    return resto.slice(datos.length);
  }

  function bch(valor, gen, bits) {                     // resto de valor·x^bits entre gen
    let r = valor << bits;
    const g = gen.toString(2).length - 1;
    for (let i = r.toString(2).length - 1; i >= g; i--) if (r & (1 << i)) r ^= gen << (i - g);
    return (valor << bits) | r;
  }

  function matriz(texto) {
    const bytes = Array.from(new TextEncoder().encode(String(texto)));
    let v = 1;
    const capacidad = (ver) => { const t = NIVEL_M[ver]; return t[1][0] * t[1][1] + (t[2] ? t[2][0] * t[2][1] : 0); };
    while (v <= 10 && 4 + (v < 10 ? 8 : 16) + bytes.length * 8 > capacidad(v) * 8) v++;
    if (v > 10) throw new Error("El texto es demasiado largo para el código QR.");
    const total = capacidad(v);

    // 1) bits: modo byte, largo, datos, terminador y relleno
    const bits = [];
    const poner = (val, n) => { for (let i = n - 1; i >= 0; i--) bits.push((val >>> i) & 1); };
    poner(4, 4); poner(bytes.length, v < 10 ? 8 : 16); bytes.forEach((b) => poner(b, 8));
    poner(0, Math.min(4, total * 8 - bits.length));
    while (bits.length % 8) bits.push(0);
    const datos = [];
    for (let i = 0; i < bits.length; i += 8) datos.push(parseInt(bits.slice(i, i + 8).join(""), 2));
    for (let p = 0; datos.length < total; p++) datos.push(p % 2 ? 0x11 : 0xec);

    // 2) bloques con su corrección, intercalados
    const [ec, g1, g2] = NIVEL_M[v], bloques = [];
    let k = 0;
    for (const [n, largo] of [g1, g2].filter(Boolean)) for (let i = 0; i < n; i++) { const d = datos.slice(k, k + largo); k += largo; bloques.push({ d, e: correccion(d, ec) }); }
    const palabras = [];
    const maxD = Math.max(...bloques.map((b) => b.d.length));
    for (let i = 0; i < maxD; i++) bloques.forEach((b) => { if (i < b.d.length) palabras.push(b.d[i]); });
    for (let i = 0; i < ec; i++) bloques.forEach((b) => palabras.push(b.e[i]));

    // 3) dibujo de los patrones fijos
    const N = 17 + 4 * v;
    const m = Array.from({ length: N }, () => new Array(N).fill(false));
    const fijo = Array.from({ length: N }, () => new Array(N).fill(false));
    const set = (x, y, on) => { if (x >= 0 && y >= 0 && x < N && y < N) { m[y][x] = on; fijo[y][x] = true; } };
    const buscador = (cx, cy) => {
      for (let dy = -4; dy <= 4; dy++) for (let dx = -4; dx <= 4; dx++) {
        const d = Math.max(Math.abs(dx), Math.abs(dy));
        set(cx + dx, cy + dy, d !== 2 && d !== 4);
      }
    };
    buscador(3, 3); buscador(N - 4, 3); buscador(3, N - 4);
    for (let i = 0; i < N; i++) { if (!fijo[6][i]) set(i, 6, i % 2 === 0); if (!fijo[i][6]) set(6, i, i % 2 === 0); }
    const al = ALINEAR[v];
    for (const ay of al) for (const ax of al) {
      if ((ax === 6 && ay === 6) || (ax === 6 && ay === N - 7) || (ax === N - 7 && ay === 6)) continue;
      for (let dy = -2; dy <= 2; dy++) for (let dx = -2; dx <= 2; dx++) set(ax + dx, ay + dy, Math.max(Math.abs(dx), Math.abs(dy)) !== 1);
    }
    const formato = (mascara) => {
      const f = bch((0 << 3) | mascara, 0x537, 10) ^ 0x5412;     // nivel M = 00
      const b = (i) => ((f >>> i) & 1) === 1;
      for (let i = 0; i <= 5; i++) set(8, i, b(i));
      set(8, 7, b(6)); set(8, 8, b(7)); set(7, 8, b(8));
      for (let i = 9; i < 15; i++) set(14 - i, 8, b(i));
      for (let i = 0; i < 8; i++) set(N - 1 - i, 8, b(i));
      for (let i = 8; i < 15; i++) set(8, N - 15 + i, b(i));
      set(8, N - 8, true);                                       // módulo oscuro
    };
    formato(0);                                                  // reserva el lugar
    if (v >= 7) {
      const vb = bch(v, 0x1f25, 12);
      for (let i = 0; i < 18; i++) {
        const on = ((vb >>> i) & 1) === 1, a = N - 11 + (i % 3), b = Math.floor(i / 3);
        set(a, b, on); set(b, a, on);
      }
    }

    // 4) datos en zigzag
    let i = 0;
    for (let der = N - 1; der >= 1; der -= 2) {
      if (der === 6) der = 5;
      for (let vert = 0; vert < N; vert++) for (let j = 0; j < 2; j++) {
        const x = der - j, subiendo = ((der + 1) & 2) === 0, y = subiendo ? N - 1 - vert : vert;
        if (fijo[y][x]) continue;
        m[y][x] = i < palabras.length * 8 && ((palabras[i >>> 3] >>> (7 - (i & 7))) & 1) === 1;
        i++;
      }
    }

    // 5) la máscara con menos penalización
    const MASCARAS = [(x, y) => (x + y) % 2 === 0, (x, y) => y % 2 === 0, (x) => x % 3 === 0, (x, y) => (x + y) % 3 === 0,
      (x, y) => (Math.floor(x / 3) + Math.floor(y / 2)) % 2 === 0, (x, y) => ((x * y) % 2) + ((x * y) % 3) === 0,
      (x, y) => (((x * y) % 2) + ((x * y) % 3)) % 2 === 0, (x, y) => (((x + y) % 2) + ((x * y) % 3)) % 2 === 0];
    const aplicar = (k) => { for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) if (!fijo[y][x] && MASCARAS[k](x, y)) m[y][x] = !m[y][x]; };
    let mejor = 0, menor = Infinity;
    for (let k = 0; k < 8; k++) {
      aplicar(k); formato(k);
      const p = penalizacion(m, N);
      if (p < menor) { menor = p; mejor = k; }
      aplicar(k);
    }
    aplicar(mejor); formato(mejor);
    return m;
  }

  function penalizacion(m, N) {
    let p = 0;
    const linea = (get) => {
      for (let a = 0; a < N; a++) {
        let corrida = 1;
        for (let b = 1; b <= N; b++) {
          if (b < N && get(a, b) === get(a, b - 1)) corrida++;
          else { if (corrida >= 5) p += corrida - 2; corrida = 1; }
        }
        for (let b = 0; b + 10 < N; b++) {                       // 1:1:3:1:1 con 4 claros a un lado
          const s = Array.from({ length: 11 }, (_, i) => (get(a, b + i) ? 1 : 0)).join("");
          if (s === "10111010000" || s === "00001011101") p += 40;
        }
      }
    };
    linea((a, b) => m[a][b]); linea((a, b) => m[b][a]);
    let oscuros = 0;
    for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) {
      if (m[y][x]) oscuros++;
      if (x < N - 1 && y < N - 1 && m[y][x] === m[y][x + 1] && m[y][x] === m[y + 1][x] && m[y][x] === m[y + 1][x + 1]) p += 3;
    }
    p += Math.floor(Math.abs(oscuros * 20 - N * N * 10) / (N * N)) * 10;
    return p;
  }

  function svg(texto, op = {}) {
    const m = matriz(texto), N = m.length, borde = op.borde ?? 4, t = N + borde * 2;
    let d = "";
    for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) if (m[y][x]) d += `M${x + borde} ${y + borde}h1v1h-1z`;
    return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${t} ${t}" shape-rendering="crispEdges"${op.clase ? ` class="${op.clase}"` : ""}>` +
      `<rect width="${t}" height="${t}" fill="#fff"/><path d="${d}" fill="#000"/></svg>`;
  }

  window.QR = { matriz, svg };
})();
