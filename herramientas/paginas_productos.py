#!/usr/bin/env python3
"""Una página por producto (p/<id>/index.html) para compartir en WhatsApp, Facebook e Instagram.

Cada página lleva sus metadatos (título, descripción, precio y foto) para que el enlace se vea con
la foto y el precio del producto, y los datos de producto para Google (JSON-LD).

Lee el catálogo público de Supabase (la misma llave pública de assets/js/config.js: no necesita
secretos) y escribe:
  - p/<id>/index.html          una página por producto activo
  - assets/img/p/<id>-<h>.jpg  la imagen de vista previa (1200×630) de los que tienen foto
  - sitemap.xml                la página principal y todas las de productos
Solo reescribe los archivos que cambiaron (así cada corrida cambia poco en el repositorio).
Un producto que se desactiva deja una página de "ya no está disponible" (el enlace no se rompe).

Uso:  python3 herramientas/paginas_productos.py            (con internet, desde la raíz del repo)
      python3 herramientas/paginas_productos.py --datos x.json   (pruebas sin internet)
"""
import datetime
import hashlib
import html
import io
import json
import os
import re
import sys
import urllib.parse
import urllib.request

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DOMINIO = "https://xn--lacampiacr-z9a.com"
CARPETA = os.path.join(RAIZ, "p")
IMGS = os.path.join(RAIZ, "assets", "img", "p")
NEGOCIO = "Almacén La Campiña"
TZ_CR = datetime.timezone(datetime.timedelta(hours=-6))
esc = lambda s: html.escape(str(s if s is not None else ""), quote=True)


# ---------- configuración pública del sitio ----------
def config():
    t = open(os.path.join(RAIZ, "assets", "js", "config.js"), encoding="utf-8").read()
    v = lambda k: (re.search(k + r':\s*"([^"]*)"', t) or [None, ""])[1]
    return {"url": v("SUPABASE_URL"), "llave": v("SUPABASE_ANON_KEY"), "whatsapp": v("WHATSAPP"),
            "telefono": v("TELEFONO"), "direccion": v("DIRECCION")}


def robots_del_sitio():
    """Las páginas de productos siguen lo mismo que la página principal (index / noindex)."""
    t = open(os.path.join(RAIZ, "index.html"), encoding="utf-8").read()
    m = re.search(r'<meta name="robots" content="([^"]+)"', t)
    return m.group(1) if m else "index, follow"


def pedir(cfg, ruta):
    req = urllib.request.Request(cfg["url"] + "/rest/v1/" + ruta,
                                 headers={"apikey": cfg["llave"], "Authorization": "Bearer " + cfg["llave"]})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.loads(r.read().decode("utf-8"))


def leer_catalogo(cfg):
    cols = "id,nombre,descripcion,precio,unidad,categoria_id,imagen_url,agotado,precio_oferta,oferta_hasta"
    prods, desde = [], 0
    while True:
        lote = pedir(cfg, f"productos?select={cols}&activo=eq.true&order=id&limit=1000&offset={desde}")
        prods += lote
        if len(lote) < 1000:
            break
        desde += 1000
    cats = {c["id"]: c["nombre"] for c in pedir(cfg, "categorias?select=id,nombre")}
    aj = {a["clave"]: a["valor"] for a in pedir(cfg, "ajustes?select=clave,valor")}
    return prods, cats, aj


# ---------- dinero y textos ----------
def colones(n):
    """Como en el sitio: ₡12 500 y ₡1 250,5"""
    ent, dec = f"{float(n):,.2f}".split(".")
    dec = dec.rstrip("0")
    return "₡" + ent.replace(",", "\u00a0") + ("," + dec if dec else "")


def hoy_cr():
    return datetime.datetime.now(TZ_CR).date().isoformat()


def oferta_vigente(p):
    return p.get("precio_oferta") not in (None, 0) and float(p["precio_oferta"]) > 0 and p.get("oferta_hasta") and str(p["oferta_hasta"]) >= hoy_cr()


def precio_de(p):
    if oferta_vigente(p):
        return float(p["precio_oferta"])
    return float(p["precio"]) if p.get("precio") is not None else None


def recortar(t, n):
    t = re.sub(r"\s+", " ", str(t or "")).strip()
    return t if len(t) <= n else t[: n - 1].rstrip() + "…"


def wa(numero, msg):
    return f"https://wa.me/{re.sub(r'[^0-9]', '', numero)}?text=" + urllib.parse.quote(msg)


# ---------- imagen de vista previa ----------
def imagen_vista(p):
    """Foto del producto en un lienzo blanco de 1200×630 con el logo. Devuelve la ruta pública o None."""
    url = p.get("imagen_url") or ""
    if not url.startswith("https://"):
        return None
    h = hashlib.sha1(url.encode()).hexdigest()[:10]
    nombre = f"{p['id']}-{h}.jpg"
    destino = os.path.join(IMGS, nombre)
    if os.path.exists(destino):
        return "/assets/img/p/" + nombre
    try:
        from PIL import Image
        local = url[len(DOMINIO) + 1:] if url.startswith(DOMINIO + "/") else None    # fotos que están en el propio sitio
        if local and os.path.exists(os.path.join(RAIZ, *local.split("/"))):
            foto = Image.open(os.path.join(RAIZ, *local.split("/"))).convert("RGBA")
        else:
            with urllib.request.urlopen(url, timeout=60) as r:
                foto = Image.open(io.BytesIO(r.read())).convert("RGBA")
        lienzo = Image.new("RGB", (1200, 630), (255, 255, 255))
        foto.thumbnail((1080, 560))
        lienzo.paste(foto, ((1200 - foto.width) // 2, (630 - foto.height) // 2), foto)
        marca = os.path.join(RAIZ, "assets", "img", "marca.png")
        if os.path.exists(marca):
            m = Image.open(marca).convert("RGBA")
            m.thumbnail((110, 110))
            lienzo.paste(m, (1200 - m.width - 24, 630 - m.height - 20), m)
        os.makedirs(IMGS, exist_ok=True)
        lienzo.save(destino, "JPEG", quality=82, optimize=True, progressive=True)
        return "/assets/img/p/" + nombre
    except Exception as e:  # sin la foto la página sigue con la imagen general de la tienda
        print(f"  aviso: sin imagen para {p['id']}: {e}", file=sys.stderr)
        return None


# ---------- la página ----------
def pagina(p, cats, aj, cfg, robots):
    pid = p["id"]
    url = f"{DOMINIO}/p/{pid}/"
    nombre = recortar(p["nombre"], 120)
    cat = cats.get(p.get("categoria_id"), "")
    precio = precio_de(p)
    oferta = oferta_vigente(p) and p.get("precio") is not None
    unidad = (p.get("unidad") or "").strip()
    desc = recortar(p.get("descripcion"), 600)
    tel = aj.get("telefono") or cfg["telefono"]
    numero_wa = aj.get("whatsapp") or cfg["whatsapp"]
    direccion = aj.get("direccion") or cfg["direccion"]
    img_vista = imagen_vista(p)
    og_img = DOMINIO + (img_vista or "/assets/img/og.jpg")
    foto = p.get("imagen_url") if str(p.get("imagen_url") or "").startswith("https://") else ""
    if foto.startswith(DOMINIO + "/"):
        foto = foto[len(DOMINIO):]           # foto del propio sitio: ruta local

    partes = [colones(precio) + (" (oferta)" if oferta else "") if precio is not None else "Precio a consultar"]
    if unidad:
        partes.append(f"se vende por {unidad}")
    if p.get("agotado"):
        partes.append("agotado por ahora")
    meta_desc = recortar(" · ".join(partes) + f". {desc + ' ' if desc else ''}{NEGOCIO}, Cariari. Pida en línea o por WhatsApp.", 300)
    titulo = f"{nombre}{' · ' + colones(precio) if precio is not None else ''} | {NEGOCIO}"

    ld = {"@context": "https://schema.org", "@type": "Product", "name": nombre, "url": url, "sku": str(pid),
          "image": [og_img] + ([DOMINIO + foto if foto.startswith("/") else foto] if foto else []), "brand": {"@type": "Brand", "name": NEGOCIO}}
    if desc:
        ld["description"] = desc
    if cat:
        ld["category"] = cat
    if precio is not None:
        ld["offers"] = {"@type": "Offer", "price": f"{precio:.2f}", "priceCurrency": "CRC", "url": url,
                        "availability": "https://schema.org/OutOfStock" if p.get("agotado") else "https://schema.org/InStock",
                        "seller": {"@type": "Organization", "name": NEGOCIO}}
    ld_txt = json.dumps(ld, ensure_ascii=False).replace("</", "<\\/")

    precio_html = (f'{esc(colones(precio))}{f" <s>{esc(colones(p["precio"]))}</s>" if oferta else ""} <small>aprox.</small>'
                   if precio is not None else "Precio a consultar")
    nota = ("Agotado por ahora. Pregúntenos por WhatsApp cuándo vuelve a llegar." if p.get("agotado")
            else (f"Precio de oferta hasta el {esc(datetime.date.fromisoformat(str(p['oferta_hasta'])[:10]).strftime('%d/%m/%Y'))}. " if oferta else "")
            + ("Precio aproximado: se lo confirmamos al revisar su pedido." if precio is not None else "Agréguelo a su pedido y le enviamos el precio."))
    precio_meta = (f'\n  <meta property="product:price:amount" content="{precio:.2f}" />\n  <meta property="product:price:currency" content="CRC" />'
                   if precio is not None else "")
    img_wh = '\n  <meta property="og:image:width" content="1200" />\n  <meta property="og:image:height" content="630" />'

    return f"""<!DOCTYPE html>
<html lang="es-CR">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0, viewport-fit=cover" />
  <meta http-equiv="Content-Security-Policy" content="default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data: https://*.supabase.co; font-src 'self'; connect-src 'self'; base-uri 'self'; form-action 'self'; object-src 'none'; upgrade-insecure-requests" />
  <meta name="referrer" content="strict-origin-when-cross-origin" />
  <title>{esc(titulo)}</title>
  <meta name="robots" content="{esc(robots)}" />
  <meta name="description" content="{esc(meta_desc)}" />
  <link rel="canonical" href="{url}" />
  <meta name="theme-color" content="#ffffff" />
  <meta property="og:type" content="product" />
  <meta property="og:site_name" content="{esc(NEGOCIO)}" />
  <meta property="og:locale" content="es_CR" />
  <meta property="og:title" content="{esc(nombre + (' · ' + colones(precio) if precio is not None else ''))}" />
  <meta property="og:description" content="{esc(meta_desc)}" />
  <meta property="og:url" content="{url}" />
  <meta property="og:image" content="{esc(og_img)}" />{img_wh}
  <meta property="og:image:alt" content="{esc(nombre)}" />{precio_meta}
  <meta name="twitter:card" content="summary_large_image" />
  <meta name="twitter:title" content="{esc(nombre)}" />
  <meta name="twitter:description" content="{esc(meta_desc)}" />
  <meta name="twitter:image" content="{esc(og_img)}" />
  <link rel="icon" href="/assets/img/icono-192.png" />
  <link rel="apple-touch-icon" href="/assets/img/apple-touch-icon.png" />
  <link rel="preload" href="/assets/fonts/barlow-latin-600-normal.woff2" as="font" type="font/woff2" crossorigin />
  <link rel="stylesheet" href="/assets/css/producto.css" />
  <script type="application/ld+json">{ld_txt}</script>
  <script src="/assets/js/producto.js" defer></script>
</head>
<body>
  <header class="pp-top"><a href="/" aria-label="{esc(NEGOCIO)}, inicio"><img src="/assets/img/logo-nav.png" alt="{esc(NEGOCIO)}" width="190" height="48" /></a></header>
  <main class="pp">
    <div class="pp__foto">{f'<img src="{esc(foto)}" alt="{esc(nombre)}" />' if foto else '<img class="pp__sinfoto" src="/assets/img/marca.png" alt="" />'}</div>
    <div class="pp__info">
      {f'<p class="pp__cat">{esc(cat)}</p>' if cat else ''}
      <h1>{esc(nombre)}</h1>
      <p class="pp__precio">{precio_html}</p>
      {f'<p class="pp__meta">Se vende por: <b>{esc(unidad)}</b></p>' if unidad else ''}
      <p class="pp__nota">{nota}</p>
      {f'<p class="pp__desc">{esc(desc)}</p>' if desc else ''}
      <div class="pp__btns">
        <a class="btn btn--amarillo" href="/#p{pid}">Pedirlo en la tienda en línea</a>
        <a class="btn btn--linea" href="{esc(wa(numero_wa, f'¡Hola, {NEGOCIO}! Quisiera consultar por: {nombre} ({url})'))}" target="_blank" rel="noopener noreferrer">Consultar por WhatsApp</a>
        <button type="button" class="btn btn--linea" id="btnCompartir" data-url="{url}" data-titulo="{esc(nombre)}" hidden>Compartir</button>
      </div>
    </div>
  </main>
  <footer class="pp-pie">
    <p><b>{esc(NEGOCIO)}</b> · {esc(direccion)}</p>
    <p>{f'Tel. {esc(tel)} · ' if tel else ''}<a href="/">Ver todo el catálogo</a></p>
  </footer>
</body>
</html>
"""


def pagina_retirada(pid):
    return f"""<!DOCTYPE html>
<html lang="es-CR">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>Producto no disponible | {NEGOCIO}</title>
  <meta name="robots" content="noindex" />
  <link rel="canonical" href="{DOMINIO}/" />
  <meta property="og:title" content="{NEGOCIO}" />
  <meta property="og:image" content="{DOMINIO}/assets/img/og.jpg" />
  <link rel="stylesheet" href="/assets/css/producto.css" />
</head>
<body>
  <header class="pp-top"><a href="/"><img src="/assets/img/logo-nav.png" alt="{NEGOCIO}" width="190" height="48" /></a></header>
  <main class="pp pp--fuera">
    <div class="pp__info">
      <h1>Este producto ya no está en el catálogo</h1>
      <p class="pp__nota">Vea lo que tenemos en la tienda en línea o pregúntenos por WhatsApp.</p>
      <div class="pp__btns"><a class="btn btn--amarillo" href="/">Ver el catálogo</a></div>
    </div>
  </main>
</body>
</html>
"""


def escribir(ruta, texto):
    """Escribe solo si cambió. Devuelve True si escribió."""
    if os.path.exists(ruta) and open(ruta, encoding="utf-8").read() == texto:
        return False
    os.makedirs(os.path.dirname(ruta), exist_ok=True)
    with open(ruta, "w", encoding="utf-8", newline="\n") as f:
        f.write(texto)
    return True


def main():
    cfg = config()
    if "--datos" in sys.argv:
        d = json.load(open(sys.argv[sys.argv.index("--datos") + 1], encoding="utf-8"))
        prods, cats, aj = d["productos"], {c["id"]: c["nombre"] for c in d["categorias"]}, d.get("ajustes", {})
    else:
        prods, cats, aj = leer_catalogo(cfg)
    if len(prods) < 10:
        sys.exit(f"Solo llegaron {len(prods)} productos: no se toca nada (¿falló la consulta?).")
    robots = robots_del_sitio()
    activos = {str(p["id"]) for p in prods}
    nuevas = cambiadas = retiradas = 0
    for p in prods:
        ruta = os.path.join(CARPETA, str(p["id"]), "index.html")
        existia = os.path.exists(ruta)
        if escribir(ruta, pagina(p, cats, aj, cfg, robots)):
            nuevas += not existia
            cambiadas += existia
    # productos que se desactivaron: la página dice que ya no está
    if os.path.isdir(CARPETA):
        for d in os.listdir(CARPETA):
            if d.isdigit() and d not in activos and escribir(os.path.join(CARPETA, d, "index.html"), pagina_retirada(d)):
                retiradas += 1
    # imágenes de vista previa que ya no se usan (la foto cambió)
    usadas = set()
    for p in prods:
        u = p.get("imagen_url") or ""
        if u.startswith("https://"):
            usadas.add(f"{p['id']}-{hashlib.sha1(u.encode()).hexdigest()[:10]}.jpg")
    if os.path.isdir(IMGS):
        for f in os.listdir(IMGS):
            if f.endswith(".jpg") and f not in usadas:
                os.remove(os.path.join(IMGS, f))
    # sitemap
    urls = [f"  <url><loc>{DOMINIO}/</loc><changefreq>weekly</changefreq></url>"]
    urls += [f"  <url><loc>{DOMINIO}/p/{p['id']}/</loc></url>" for p in sorted(prods, key=lambda x: x["id"])]
    escribir(os.path.join(RAIZ, "sitemap.xml"),
             '<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n' + "\n".join(urls) + "\n</urlset>\n")
    print(f"Productos: {len(prods)} · páginas nuevas: {nuevas} · cambiadas: {cambiadas} · retiradas: {retiradas}")


if __name__ == "__main__":
    main()
