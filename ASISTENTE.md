# Facturar desde Claude (o ChatGPT)

Con el conector, el administrador o un empleado le escribe al asistente algo como *“factúrele 3 cementos a Constructora Ríos, cédula 3-101-123456, pagó por SINPE, comprobante 2026…”*. El asistente busca los productos, arma la venta con los precios del catálogo, **muestra el resumen y espera el sí** antes de emitir.

Sirve con **Claude gratis** (el plan gratis permite un conector personalizado). En ChatGPT necesita un plan pagado (modo desarrollador).

## Qué puede hacer

| Herramienta | Qué hace |
|---|---|
| `buscar_productos` | Busca por nombre o código: precio de hoy (con oferta), existencia, si tiene CABYS. |
| `consultar_cedula` | Nombre y tipo de cédula en Hacienda, para la factura. |
| `preparar_venta` | Arma y revisa una venta **de contado** sin guardar nada. Devuelve el resumen y un código de confirmación. |
| `emitir_venta` | Con ese código: guarda la venta, anota el cobro y emite el tiquete o la factura. El código vence en 15 minutos y solo sirve para el usuario que la preparó. |
| `ventas_del_dia` | Lo vendido en el día, por medio de pago, y los SINPE sin verificar. |
| `clientes_credito` | Saldos y vencidos de los clientes de crédito. |

**Por aquí no:** ventas a crédito, apartados, descuentos, exoneraciones ni notas de crédito. Esas se hacen en el panel, donde piden sus autorizaciones.

**Los permisos son los del usuario que conectó:** la base aplica las mismas reglas que en el panel. Si el usuario no puede facturar, o si está encendido *Solo el administrador cobra* o el *PIN al cobrar*, el asistente lo dice y la venta queda guardada para cobrarla en el panel.

## Encenderlo (una vez)

1. **Supabase → Authentication → URL Configuration → Site URL:** `https://xn--lacampiacr-z9a.com` (es lacampiñacr.com escrito como lo entiende el navegador).
2. **Supabase → Authentication → OAuth Server:**
   - Encender **OAuth 2.1 Server**.
   - **Authorization path:** `/oauth/consent/`
   - Encender **Allow dynamic client registration** (así Claude se registra solo).
3. Hacer merge de este cambio y esperar a que GitHub Pages publique la página `oauth/consent/`.
4. **GitHub → Actions → Publicar funciones de Supabase → Run workflow → asistente.**

## Conectarlo en Claude

1. En Claude: **Plugins → Agregar conector personalizado** (en algunas versiones: Configuración → Conectores).
2. Nombre: `La Campiña`. URL: `https://osuhkkojtwweepniwxtp.supabase.co/functions/v1/asistente`
3. **Conectar** → se abre la página del almacén → entrar con el usuario del panel (y el código del autenticador si lo usa) → **Permitir**.
4. Probar: *“¿Cuánto vendimos hoy?”* y después un tiquete pequeño.

Para quitarlo: desconectarlo en Claude. Cada conexión cuenta como un usuario activo de Supabase (el mismo usuario en varios asistentes cuenta una vez).

## Si algo falla

- **“OAuth discovery failed” o no abre la página:** revise el paso 2 y que la Site URL sea la del paso 1.
- **La página dice que el pedido venció:** vuelva a tocar *Conectar* en Claude (el pedido dura 10 minutos).
- **Conecta, pero dice “No tiene permiso” con un administrador:** avise; puede ser que Supabase no pase el nivel del autenticador a la conexión del asistente.
- **“Invalid JWT” al publicar o conectar:** en Supabase → Settings → JWT Keys, pase a las llaves nuevas (asimétricas).
