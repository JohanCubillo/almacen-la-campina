# Google, dominio propio y app del panel

## 1. Mostrarlo en Google

Desde diciembre 2026 el sitio ya está abierto a Google (`index, follow` en `index.html`).
Las páginas de cada producto (`p/<id>/`) copian lo mismo en la siguiente corrida de la acción
**Páginas de productos** (cada 3 horas, o a mano en Actions).

Lo que Google y Facebook leen:

- Ficha del negocio para Google (tipo ferretería, dirección, teléfono, Facebook) dentro de `index.html`.
- Imagen para compartir en WhatsApp y Facebook: `assets/img/og.jpg` (1200 × 630); cada producto con foto tiene la suya.
- `sitemap.xml` con la página principal y todas las de productos. Las páginas del panel y de “Mi pedido” no se indexan.

Para volver a esconderlo: en `index.html` poner `<meta name="robots" content="noindex, nofollow" />` y correr la acción.

## 2. Perfil de Google (Google Maps)

Es lo que más clientes trae en un pueblo: aparece cuando alguien busca “ferretería Cariari”.

1. Entre a <https://business.google.com> con la cuenta de Google del dueño.
2. Busque “Almacén La Campiña”. Si ya existe, pida administrarlo. Si no, créelo como **Ferretería**.
3. Dirección: 150 m noreste del cruce de Perdiz, Barrio San Marcos, Cariari. Ponga el pin exacto en el mapa.
4. Teléfono 4711-8869, horario y el sitio web (la dirección de GitHub Pages o el dominio propio).
5. Google pide verificar el negocio (por video, llamada o carta). Siga sus pasos.
6. Suba fotos del local, de la entrada y de los productos.

## 3. Google Search Console

1. Entre a <https://search.google.com/search-console> y agregue la propiedad con el prefijo de la URL del sitio.
2. Verifíquela con la opción de etiqueta HTML (se agrega una línea `<meta>` en `index.html`).
3. En **Sitemaps** envíe `sitemap.xml`.

## 4. Dominio propio: lacampiñacr.com

El dominio se compró en GoDaddy. En las configuraciones técnicas se escribe con su forma sin ñ: **`xn--lacampiacr-z9a.com`** (los navegadores lo muestran como lacampiñacr.com).

**Importante:** nunca ponga el dominio en GitHub (*Custom domain*) antes de que el DNS apunte a GitHub. Si lo hace, la página y el panel se van a la página de estacionamiento de GoDaddy (ya pasó una vez).

### Paso 1 · DNS en GoDaddy
GoDaddy → **Mis productos → lacampiñacr.com → DNS**:

1. En **Reenvío** (*Forwarding*): si hay alguno, bórrelo.
2. Borre los registros **A** con nombre **@** que digan *Parked* o que tengan 3.33.130.190 / 15.197.148.33.
3. Agregue estos (TTL 1 hora):

   | Tipo | Nombre | Valor |
   |---|---|---|
   | A | @ | 185.199.108.153 |
   | A | @ | 185.199.109.153 |
   | A | @ | 185.199.110.153 |
   | A | @ | 185.199.111.153 |
   | CNAME | www | johancubillo.github.io |

   (Si ya hay un CNAME `www` que apunta a `@`, edítelo con ese valor.)
4. **No toque** los registros de Resend: `resend._domainkey` (TXT) y los de `send` (MX y TXT). Son los de los correos.

### Paso 2 · Antes de cambiar
- Instale el programa de escritorio nuevo (1.0.1 o más), que acepta las dos direcciones.
- En cada compu, que el panel no tenga nada **por enviar** (ventas o pagos hechos sin internet): al cambiar de dirección, lo guardado en la compu se queda en la dirección vieja.
- Hágalo con el almacén cerrado: mientras GitHub saca el certificado (de minutos a una hora), la página puede no abrir.

### Paso 3 · GitHub
Repositorio → **Settings → Pages → Custom domain** → `xn--lacampiacr-z9a.com` → **Save**. Cuando salga *DNS check successful* y el certificado esté listo, marque **Enforce HTTPS**. La dirección vieja (`johancubillo.github.io/almacen-la-campina/`) pasa sola a la nueva.

### Paso 4 · Después
- `index.html` (`og:url`, `og:image`, `canonical`, la ficha `ld+json`), `sitemap.xml` y `robots.txt` con la dirección nueva.
- Fotos y aviso de Telegram, en el SQL Editor:
  ```sql
  update public.productos
     set imagen_url = replace(imagen_url, 'https://johancubillo.github.io/almacen-la-campina/', 'https://xn--lacampiacr-z9a.com/')
   where imagen_url like 'https://johancubillo.github.io/almacen-la-campina/%';
  update public.avisos set panel_url = 'https://xn--lacampiacr-z9a.com/admin.html' where id = 1;
  ```
- Supabase → **Edge Functions → Secrets**: si existe `PANEL_ORIGENES`, que diga
  `https://johancubillo.github.io,https://xn--lacampiacr-z9a.com,https://www.xn--lacampiacr-z9a.com`
  (si no existe, no hace falta: las funciones ya traen esas direcciones).
- Supabase → **Authentication → URL Configuration**: *Site URL* `https://xn--lacampiacr-z9a.com/`.
- Cada usuario entra de nuevo (contraseña y código), y se vuelve a instalar el ícono del panel en celulares y compus.
- Google Business y Search Console: la dirección nueva.

## 5. El panel como app en el celular

El panel ya se puede instalar como app:

- **Android (Chrome):** abra `.../admin.html` → menú ⋮ → **Agregar a la pantalla principal** o **Instalar app**.
- **iPhone (Safari):** abra `.../admin.html` → botón **Compartir** → **Agregar a inicio**.

Queda con su ícono y se abre sin la barra del navegador. Pide el mismo correo, contraseña y código de 6 dígitos.
