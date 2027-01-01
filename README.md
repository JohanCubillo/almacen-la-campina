# Almacén La Campiña — tienda en línea con pedidos y control de pagos SINPE

Sitio estático en **GitHub Pages** con base de datos en **Supabase** (plan gratis).

- **Tienda** (`index.html`): catálogo con fotos, filtros, ofertas con fecha, productos agotados, **calculadora de láminas** (techo y PVC), carrito con **envío a domicilio por zonas** y **solicitud de factura electrónica**, pedido con código y comprobante SINPE opcional.
- **Mi pedido** (`pedido.html`): el cliente ve su pedido con **código + teléfono** (sin crear cuenta), si ya está **listo**, la entrega, la factura, y sube el comprobante.
- **Panel** (`admin.html`): pedidos y ventas, comprobantes, caja SINPE, **reportes**, productos (con **importar/descargar Excel**, agotado y ofertas), categorías y datos del negocio (envío, **avisos por Telegram**). Entra con contraseña + código del celular (MFA). Se instala como app en el celular.

En línea: https://johancubillo.github.io/almacen-la-campina/

---

## 1. Supabase

1. **SQL Editor → New query** → pegar `supabase/schema.sql` → **Run**. **Solo la primera vez** (con la base vacía): después de v4 ya no se vuelve a correr.
2. **SQL Editor → New query** → pegar `supabase/v4_mejoras.sql` → **Run**. Agrega agotado, ofertas, envío, factura, avisos, Excel y reportes. **Siempre después de `schema.sql`** (si vuelve a correr `schema.sql`, corra también este).
3. **SQL Editor → New query** → pegar `supabase/productos_iniciales.sql` → **Run**. Carga los productos con fotos de su Facebook y oculta los de ejemplo. (`precios_aproximados.sql` llena los precios que falten.)
4. **SQL Editor → New query** → pegar `supabase/v4_datos.sql` → **Run**. Activa el envío con los barrios de Cariari y su precio aproximado (se cambian en Datos del negocio).
5. **SQL Editor → New query** → pegar `supabase/v5_sin_internet.sql` → **Run**. Permite enviar las ventas hechas sin internet sin que se dupliquen.
6. **SQL Editor → New query** → pegar `supabase/v6_espacio.sql` → **Run**. Muestra el espacio usado y permite limpiar fotos de comprobantes viejos.
7. **SQL Editor → New query** → pegar `supabase/v7_monto_completo.sql` → **Run**. El cliente ya no escribe el monto: el comprobante queda por el saldo completo del pedido.
8. **SQL Editor → New query** → pegar `supabase/v8_consultas.sql` → **Run**. Activa el formulario de preguntas y la pestaña *Preguntas* del panel.
9. **SQL Editor → New query** → pegar `supabase/v9_inventario.sql` → **Run**. Agrega código, existencia y CABYS a los productos y permite importar el inventario de Moriah.
10. **SQL Editor → New query** → pegar `supabase/v11_precios.sql` → **Run**. Activa *Ajuste de precios* (varios a la vez, con documento y observación) y el historial *Movimientos* de cada cambio de precio.
11. **SQL Editor → New query** → pegar `supabase/v12_inventario.sql` → **Run**. Las ventas bajan la existencia, las anulaciones la devuelven, y activa la pestaña *Inventario* (entradas de mercadería y movimientos).
12. **SQL Editor → New query** → pegar `supabase/v13_credito.sql` → **Run**. Activa la pestaña *Crédito* (clientes, límite, plazo, abonos y estado de cuenta) y la opción *Crédito* en las ventas.
13. **SQL Editor → New query** → pegar `supabase/v14_caja.sql` → **Run**. Activa abrir y cerrar caja (fondo, entradas y salidas de efectivo, conteo y cierre impreso) en la pestaña *Caja*.
14. **SQL Editor → New query** → pegar `supabase/v15_mas_vendidos.sql` → **Run**. Anota lo que más se vende al importar el inventario de Moriah, para ponerle foto primero a eso (**Productos → Fotos**). Correrlo **antes** de importar el Excel de Moriah.
15. **SQL Editor → New query** → pegar `supabase/v16_bitacora.sql` → **Run**. Bitácora con nombres y "antes → después", pestaña *Bitácora*, usuarios con rol, y las ventas ya no se borran: se anulan (con nota de crédito si tienen comprobante electrónico). Solo el administrador borra, con motivo.
16. **SQL Editor → New query** → pegar `supabase/v17_permisos.sql` → **Run**. Empleados con usuario y permisos (el administrador les marca qué pueden usar). Después publique la función **`usuarios`** (ver *Usuarios y permisos* más abajo).
17. **SQL Editor → New query** → pegar `supabase/v18_cheque_saldos_apartados.sql` → **Run** (después de v17). Pago con **cheque**, **pasar los saldos de crédito de Moriah** y **apartados**. Ver *Pasar de Moriah: saldos de crédito y apartados* más abajo.
18. **SQL Editor → New query** → pegar `supabase/v19_sin_internet.sql` → **Run** (después de v18). Trabajar **sin internet**: crédito, apartados, abonos, caja y comprobantes electrónicos que se mandan solos al volver la conexión. Ver *Sin internet* más abajo.
18b. **SQL Editor → New query** → pegar `supabase/v20_actividad_caecr.sql` → **Run**. Acepta el código de actividad como lo da TRIBU-CR (ej. `6201.0`).
18c. **SQL Editor → New query** → pegar `supabase/v21_compras_ajustes.sql` → **Run** (después de v20). Salidas y conteos de inventario, compras a crédito y proveedores, facturas recibidas y la lista para dejar Moriah. Si algún día vuelve a correr v12 o v17, corra otra vez v21 al final.
18d. **SQL Editor → New query** → pegar `supabase/v27_cobra_admin.sql` → **Run** (después de v26). Interruptor **Solo el administrador cobra** (ver *Solo el administrador cobra* más abajo). Si algún día vuelve a correr v13, v19 o v24, corra otra vez v27 al final.
18e. **SQL Editor → New query** → pegar `supabase/v28_margen_precios.sql` → **Run** (después de v27). **Descuento máximo en la venta** y el lápiz ✎ para cambiar precios (ver *Precios en la venta*). Si algún día vuelve a correr v17 o v24, corra otra vez v28 al final.
18f. *(Cuando tenga dominio propio)* **SQL Editor → New query** → pegar `supabase/v29_correos.sql` → **Run**, y seguir **CORREO.md**: las facturas le llegan al cliente por correo (PDF + XML) y el panel avisa si se llega al límite de correos del mes.
18g. **SQL Editor → New query** → pegar `supabase/v30_respaldo_nube.sql` → **Run**, y seguir **RESPALDO.md**: respaldo automático de la base de datos en Google Drive cada noche (el panel avisa si falla).
18h. **SQL Editor → New query** → pegar `supabase/v31_proformas_ganancia.sql` → **Run** (después de v28). **Proformas**, el costo en cada venta y **Reportes → Ganancia** (ver *Proformas* y *Ganancia*). Si algún día vuelve a correr v17, v24 o v28, corra otra vez v31 al final.
18i. **SQL Editor → New query** → pegar `supabase/v32_pin_cobro.sql` → **Run** (después de v27). **PIN al cobrar** por empleado (ver *PIN al cobrar*).
18j. **SQL Editor → New query** → pegar `supabase/v33_pin_arreglo.sql` → **Run** (después de v32). El PIN ya no se salta con la nota "Registrado sin internet"; todo pago sin PIN queda marcado *Cobrado sin internet*.
18k. **SQL Editor → New query** → pegar `supabase/v34_pedidos_web_inventario.sql` → **Run** (después de v33). Los pedidos de la página no bajan la existencia hasta que alguien del almacén los abre en el panel (evita que pedidos falsos dejen la tienda agotada).
18l. **SQL Editor → New query** → pegar `supabase/v35_importar_iva.sql` → **Run** (después de v34). *Importar de Excel* toma el **IVA** de cada producto del inventario de Moriah (antes todo quedaba al 13 %) y pasa el **costo** de Moriah (sin IVA) a costo con IVA. Los que en Moriah vienen con IVA 0 no se cambian: revíselos con el contador.
18m. **SQL Editor → New query** → pegar `supabase/v36_copia_local.sql` → **Run** (después de v35), y publicar la función **`copia`** (*Actions → Publicar funciones de Supabase → copia*). **Compu servidor**: ver *Compu servidor (copia local)*.
18n. **SQL Editor → New query** → pegar `supabase/v37_sin_abonado_moriah.sql` → **Run** (después de v36). Quita el medio de pago "Abonado en Moriah".
18o. **SQL Editor → New query** → pegar `supabase/v38_condiciones_credito.sql` → **Run** (después de v37), y publicar la función **`facturar`**. En **Datos del negocio → Condiciones de las ventas a crédito** se escribe el texto: sale en el recibo y en el PDF de las ventas a crédito, con líneas para Nombre, Firma y N.º de cédula.
18p. **SQL Editor → New query** → pegar `supabase/v39_proveedores_ordenes.sql` → **Run** (después de v38). Historial de compras por proveedor y órdenes de compra.
18q. **SQL Editor → New query** → pegar `supabase/v40_reemplazo_rechazados.sql` → **Run** (después de v39) y publicar la función **`facturar`**. Comprobantes rechazados: motivo claro y reemplazo con el código 16.
18r. **SQL Editor → New query** → pegar `supabase/v41_interes_mora.sql` → **Run** (después de v40). Interés por mora que se puede encender en Datos del negocio.
18s. **SQL Editor → New query** → pegar `supabase/v42_sesion.sql` → **Run** (después de v41). En **Datos del negocio → Sesión** se escoge cuánto dura la sesión sin uso (de 30 minutos a 12 horas; viene en 4 horas).
19. *(Cuando se vaya a facturar desde el panel)* **SQL Editor → New query** → pegar `supabase/v10_facturacion.sql` → **Run**, y seguir **FACTURACION.md** (función `facturar` y secretos de Hacienda).
20. **Authentication → Users → Add user** (correo + contraseña de 12+ caracteres, *Auto Confirm*).
21. Registrar al administrador (el dueño):
   ```sql
   insert into public.admins (user_id, rol)
   select id, 'administrador' from auth.users where email = 'correo-del-admin@ejemplo.com'
   on conflict (user_id) do update set rol = excluded.rol;
   ```
   Los empleados ya no se agregan así: el administrador los crea desde el panel (ver *Usuarios y permisos*). (Antes de correr v16 se usa el SQL viejo, sin `rol`.)
22. Ajustes de seguridad del Dashboard: ver **SEGURIDAD.md** (sobre todo **desactivar registros nuevos**).
23. `assets/js/config.js` lleva la **Project URL** y la **Publishable key** (`sb_publishable_…`). **Nunca** la secret / service_role.

## 2. Primer ingreso al panel

`/admin.html` → correo y contraseña → escanear el QR con Google/Microsoft Authenticator → código de 6 dígitos. (Los empleados escriben su **usuario** en vez del correo y, si no se les pide código, entran directo.) Sin ese paso la base de datos no deja modificar nada.

En **Datos del negocio**: número **SINPE Móvil** y titular, horario por día, teléfonos, **zonas de envío** (una por línea: `Cariari centro = 2000`) y **avisos por Telegram** (token de @BotFather + su Id de @userinfobot → *Enviar prueba*).

---

## Cómo compra un cliente

```
Tienda: Agregar productos al carrito  ─►  Enviar pedido (nombre + teléfono)
          │                                   │  (opcional) adjuntar comprobante SINPE
          ▼                                   ▼
   Recibe un CÓDIGO (ej. LC7K2QFM)   ──►  El pedido entra al panel en "Nuevos"
          │
          ▼
   "Mi pedido" (código + teléfono): ve el estado, cómo pagar y sube el comprobante después
   Botón "Enviar comprobante por WhatsApp": abre el menú de compartir del celular con la foto
```

- Los **precios los pone la base de datos** con el catálogo: aunque alguien manipule la página, no puede cambiar precios.
- Productos con "precio a consultar" o escritos a mano entran en ₡0: el admin les pone precio y manda el cobro por WhatsApp.
- La **oferta** se cobra solo hasta su fecha (la base de datos lo revisa). Un producto **agotado** no se puede pedir.
- El **envío** entra como un renglón más con el precio de la zona (el admin lo puede cambiar).
- Con avisos encendidos, cada pedido nuevo y cada comprobante subido llega a Telegram con el código y el enlace al panel.

## Control de ventas y SINPE (panel)

1. **Pedidos y ventas → Nuevos**: pedidos web recién llegados y comprobantes nuevos.
2. Abrir el pedido → completar precios → **Enviar cobro por WhatsApp** (total + SINPE + "en el detalle escriba LC…").
3. **Comprobantes enviados por el cliente** → *Ver comprobante* → **Registrar como pago** (copiar el Nº de referencia de la imagen) o **Rechazar** con motivo (el cliente lo ve en "Mi pedido").
4. El pago queda **Por verificar** hasta que lo vea en la app del banco → **Ya lo vi en el banco** → venta **Pagada** → entregar.
5. **Avisar que está listo**: abre WhatsApp con el mensaje para el cliente y en "Mi pedido" le sale *listo para recoger*.
6. **Factura electrónica**: el panel emite tiquetes, facturas y notas de crédito con Hacienda. Ver **FACTURACION.md**.
7. **Imprimir recibo**: escoja el papel (térmica 80 mm, 58 mm u hoja carta; queda guardado) y se abre la ventana de imprimir. Sirve con cualquier impresora instalada en la compu o el celular. Si la venta ya tiene **tiquete o factura electrónica**, el recibo lo trae: tipo, número, consecutivo, clave, IVA incluido, condición (contado o crédito) y cómo va con Hacienda, más la cédula del negocio arriba (si está en pruebas lo dice abajo). Si es **a crédito**, trae el cliente, la fecha de vencimiento, el saldo total de su cuenta en ese momento y una línea para que firme. Sin comprobante electrónico dice que es un comprobante de venta, no la factura de Hacienda.

**Productos en Excel:** *Descargar en Excel* → editar → *Importar de Excel* (actualiza por nombre, crea lo nuevo y las categorías que falten; muestra antes qué va a pasar con cada fila). También acepta CSV.

**Reportes:** vendido, cobrado, venta promedio, pedidos por la página, ventas de los últimos 12 meses, lo que más se vende y cómo pagan.

| Riesgo | Cómo se controla |
|---|---|
| Mismo comprobante usado dos veces | Nº de comprobante único; avisa en qué venta ya se usó |
| Captura falsa o editada | "Pagada" solo con pagos marcados **Ya lo vi en el banco** (queda quién y cuándo) |
| Cambiar o borrar pagos | No se editan ni se borran: se anulan con motivo |
| Borrar una venta para esconderla | No se borran: se **anulan** con motivo (con nota de crédito electrónica si tenía tiquete o factura). Solo el **administrador** puede borrar una venta sin pagos ni comprobante electrónico, escribiendo el motivo, y queda en la bitácora con todo lo que tenía |
| No saber quién hizo qué | **Bitácora**: quién, cuándo y qué cambió (antes → después). No se puede editar ni borrar |
| Bajar precios después de cobrar | Productos de la venta congelados con pagos verificados |
| Cliente adivinando pedidos ajenos | Código de 8 caracteres + teléfono; máx. 5 intentos fallidos por código cada 15 min |
| Spam de pedidos o archivos | Máx. 3 pedidos por teléfono cada 15 min; subidas solo a rutas autorizadas, 5 por pedido al día, 5 MB |
| Comprobantes expuestos | Bucket privado; solo el admin los ve con enlaces de 2 minutos |

## Solo el administrador cobra (v27)

Para que la caja (por ejemplo Tomás) arme las ventas y solo el administrador (por ejemplo Roberto) reciba la plata.

- **Encender o apagar:** **Datos del negocio → Quién cobra → Solo el administrador cobra** (solo lo ve un administrador). Apagado, todo funciona como siempre.
- **El empleado** agrega los productos y toca **Enviar a cobrar**. Si el cliente quiere factura, toca **El cliente pide factura** y pone cédula, nombre y correo: quedan guardados con la venta. No ve el cuadro **Cobrar**, ni **Registrar abono**, ni **Ya lo vi en el banco**. Las ventas a **crédito** las sigue haciendo él (no llevan cobro).
- **El administrador** recibe la venta al momento en **Ventas → Para cobrar** (con un sonido, y aviso de Windows si la ventana está minimizada). La abre, cobra, y el **tiquete o la factura electrónica sale solo** (factura si el empleado dejó los datos; si no, tiquete).
- **Sin internet** la venta no le puede llegar al administrador, así que **el empleado sí cobra** como siempre. Esos pagos quedan con la etiqueta **Cobrado sin internet** y el nombre de quien cobró, y van a la bitácora.
- Lo revisa la base de datos: aunque alguien manipule la página, con el interruptor encendido un empleado no puede registrar pagos con internet ni marcarlos como vistos en el banco. (Un empleado que sepa de computación podría hacer pasar un pago como "sin internet"; por eso queda marcado y con su nombre para que el administrador lo vea.)
- Para que el aviso llegue al momento, la tabla de ventas se agrega al tiempo real de Supabase (lo hace v27). Si no, igual aparece en menos de un minuto.

## Precios en la venta (v28)

- En la venta, el precio de un producto del catálogo **ya no se escribe directo** (para que no se cambie sin querer). Se toca el lápiz **✎** del renglón: dice el precio normal y hasta cuánto se puede bajar.
- **Datos del negocio → Precios en la venta → Descuento máximo (%)**: 15 % si no se cambia. Cuenta desde el precio que le toca al renglón (oferta, precio 2 o descuento del cliente, exoneración).
- Quien tiene permiso de **Cambiar precios** baja hasta ese porcentaje; más abajo, la base de datos no lo deja. Quien no tiene ese permiso no ve el lápiz (como antes, no baja precios). El **administrador** puede bajar más, pero el panel le pregunta *"¿Seguro que es ese precio?"*. También pregunta si el precio nuevo es más del doble del normal.
- En la misma ventanita: **Cambiar también el precio del producto** lo cambia en el catálogo y en la tienda (queda en *Movimientos* de precios).
- Renglones libres y productos "a consultar" (sin precio) se escriben directo, como siempre.

## PIN al cobrar (v32)

- En **Datos del negocio → Usuarios del panel**, a cada empleado: **Poner PIN** (4 números; el panel sugiere uno) y la casilla **Pide PIN al cobrar**. Se le pide a unos y a otros no.
- Desde ahí, antes de registrar un pago o recibir un abono, el panel le pide su PIN. Así nadie cobra con la sesión abierta de otro.
- Con internet lo revisa la base: sin el PIN de los últimos 3 minutos no acepta el pago, aunque se salten el panel. 5 intentos malos = 5 minutos bloqueado.
- Sin internet lo revisa el panel con una copia cifrada guardada en esa compu; el pago queda marcado *Cobrado sin internet* con el nombre de quien cobró.
- El PIN se guarda cifrado: nadie lo puede ver. Si se olvida, **Cambiar PIN**. El empleado lo ve la próxima vez que entre o recargue.

## Proformas (v31)

- **Ventas → Proformas → Nueva proforma**, o en una venta nueva **Guardar como proforma**. Se arma igual que una venta (mismo buscador, mismo lápiz ✎ y mismos límites de precio), pero **no rebaja inventario ni cobra**, y se puede cotizar aunque no haya existencia.
- Abajo se escoge cuántos días vale (8 si no se cambia), y opcionalmente el correo y la cédula del cliente. **Guardar proforma** le da un número (PF-00012).
- **Imprimir** sale en el papel escogido arriba en *Proformas* (Carta si no se cambia). Para mandarla en PDF: en la ventana de imprimir, escoger *Guardar como PDF*. **Enviar por WhatsApp** manda el detalle al teléfono del cliente (sin teléfono, WhatsApp pregunta a quién).
- Si el cliente acepta: **Pasar a venta**. Si ya venció, pregunta si se cobra con los precios de hoy. Al guardar o cobrar esa venta, la proforma queda como *Pasada a venta* y unida a la venta. (Si se cae el internet en ese momento, la venta queda en la compu y la proforma sigue abierta: se puede anular a mano.)
- **Copiar** hace una proforma nueva igual con los precios de hoy. **Anular** la saca de la lista (se puede volver a abrir).

## Ganancia (v31)

- El **costo** de un producto es lo que le cuesta a usted cada unidad, **con IVA**. Se pone solo con cada **Entrada de mercadería** (a mano o desde el XML del proveedor), en el producto (campo *Costo*), o de un solo golpe con **Productos → Importar de Excel** con una columna **Costo** (el *Descargar en Excel* ya la trae; celda vacía = no se cambia).
- Cada renglón de venta guarda el costo que tenía el producto ese día; si después cambia el costo, las ventas viejas no cambian.
- **Reportes → Ganancia**: lo vendido menos el costo, **sin IVA**, sin ventas anuladas y restando lo devuelto. Por producto, por categoría y por venta; se puede ordenar por *Menor margen* (los que se venden con pérdida salen en rojo) o ver los *Sin costo*. **Descargar en Excel** baja las tres listas. Las ventas de antes de tener costo se calculan con el costo de hoy (lo avisa).
- Solo cuenta lo que tiene costo: arriba dice qué porcentaje de lo vendido lo tiene.
- En la venta, quien tiene permiso de **Reportes** puede tocar **Ver ganancia** debajo del total (queda escondido para que no lo vea el cliente).
- Al bajar un precio con el lápiz ✎, nadie (salvo el administrador, que confirma) lo deja **por debajo del costo**. A su precio normal siempre se puede vender, aunque el costo esté más alto: si pasa, revise el precio.

## Programa de escritorio (.exe para Windows)

En la carpeta `escritorio/` está el panel como programa de Windows. Abre el panel publicado en su propia ventana, así que **se actualiza solo** cada vez que se publica (no hay que reinstalar), abre sin internet y **imprime los recibos directo a la impresora**, sin la ventana de imprimir. Desde la versión 1.0.2 abre directo en `lacampiñacr.com` (las versiones 1.0.0 y 1.0.1 abrían en github.io y **no abren sin internet**: instale la nueva encima).

**Descargar:** https://github.com/JohanCubillo/almacen-la-campina/releases/latest/download/LaCampina-Setup.exe

1. Descargar y abrir `LaCampina-Setup.exe`. Si Windows dice *"Windows protegió su PC"*: **Más información → Ejecutar de todas formas** (sale porque el programa no tiene un certificado de firma pagado).
2. Se instala solo y queda **La Campiña** en el escritorio y en el menú Inicio. Entrar con el usuario de siempre.
3. **Impresora:** tecla **Alt** → menú **Impresora** → escoger la térmica (o dejar *la predeterminada de Windows*). **Imprimir sin preguntar** viene marcado; desmárquelo si quiere ver la ventana de imprimir.

Cómo se arma: cada vez que se sube un cambio en `escritorio/` a GitHub, **Actions → Programa de escritorio** arma el instalador solo y lo publica en **Releases** (también se puede correr a mano con *Run workflow*). Para sacar una versión nueva del programa, suba el número de `version` en `escritorio/package.json`. Los cambios del panel **no** necesitan versión nueva del programa.

## Compu servidor (copia local)

Una compu del almacén guarda **en una carpeta suya** una copia de todo, por si algún día fallan la base de datos y la nube. Necesita el **programa de escritorio 1.1.0** o más nuevo, `v36_copia_local.sql` y la función `copia` publicada.

**Activar (solo el administrador, con el código del celular):** en esa compu, abrir el programa → **Datos del negocio → Compu servidor** → marcar **Esta compu guarda la copia local** → escoger la carpeta (por ejemplo `D:\La Campiña`) → ponerle un nombre. El programa crea las carpetas solo:

```
La Campiña\
  Comprobantes\AAAA\MM\          tiquetes, facturas y notas: XML firmado, respuesta de Hacienda y PDF
  Comprobantes (pruebas)\…        lo mismo, de cuando se facturaba en pruebas
  Recibidos\AAAA\MM\             facturas de proveedores, la respuesta del almacén y la de Hacienda
  Respaldos\AAAA-MM-DD\           la base completa: una hoja CSV por tabla (Excel) + respaldo.json.gz
  Fotos\productos\  Fotos\comprobantes\
  LEAME.txt
```

- **Comprobantes y facturas de proveedores:** al abrir el programa y cada 10 minutos, solo lo nuevo o lo que cambió (por ejemplo, cuando Hacienda acepta una factura llega su respuesta y su PDF).
- **Base completa y fotos:** una vez al día, después de las 5 p. m. (o al abrir el programa si el día anterior no se hizo). Se guardan los últimos 30 días y el del día 1 de cada mes. **Copiar todo ahora** la hace en el momento.
- Funciona mientras el programa esté abierto, **aunque quien use el panel sea un empleado**: la compu se identifica con una llave propia (guardada cifrada por Windows), no con la sesión de nadie.
- En **Compus autorizadas** se ve cada compu con su último contacto y cómo le fue. **Quitar** corta la copia al instante. Autorizar y quitar quedan en la bitácora.
- Es una copia para **consultar** (facturas, ventas, saldos, inventario) y para **reconstruir** la base. No hace que el sistema siga facturando sin la nube; para cortes de internet está el trabajo *sin internet*.
- La carpeta tiene datos de clientes, costos y ventas: cualquiera que use esa compu la puede abrir. Póngala en un usuario de Windows con contraseña y sáquele de vez en cuando una copia a una memoria USB.

## Usar el panel como programa desde el navegador (sin instalar nada)

1. En la compu del almacén, abrir el panel en **Chrome** o **Edge**: `https://lacampiñacr.com/admin.html`.
2. Entrar con el usuario del almacén y tocar **Instalar como programa** (arriba, junto al correo). Si no aparece el botón, usar el ícono de instalar en la barra de direcciones (o menú ⋮ → *Instalar La Campiña*).
3. Queda como un programa más: ícono en el escritorio y en el menú Inicio, ventana propia sin barra del navegador. Clic derecho sobre el ícono de la barra de tareas → **Anclar**.
4. Clic derecho sobre el ícono también trae accesos directos: **Nueva venta**, **Productos** y **Caja SINPE**.

- Abre aunque no haya internet (igual que el panel en el navegador: ventas sin internet que se envían solas al volver).
- Se actualiza solo: cuando se publican cambios, la próxima vez que se abre ya trae la versión nueva. No hay que reinstalar.
- Los datos siguen en Supabase, así que la tienda web, los respaldos y otras compus ven lo mismo.

**Imprimir sin la ventana de impresión (opcional, para la caja):** crear un acceso directo en el escritorio con este destino y usarlo para abrir el panel. Imprime directo en la impresora predeterminada de Windows. Solo funciona si Edge no estaba abierto antes.

```
"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe" --app=https://xn--lacampiacr-z9a.com/admin.html --kiosk-printing
```

## Pantallas que reemplazan a Moriah

| En Moriah | En el panel |
|---|---|
| Consulta Producto | **Productos**: buscador por nombre o código (sirve el lector de barras), con precio y existencia |
| Categorizar | **Categorías** (los productos de Moriah traen la categoría puesta según el nombre) |
| Ajuste de Precios + Movimientos | **Productos → Ajuste de precios**: se buscan productos, se pone el precio nuevo o un % para todos (redondea a ₡5), N.º de documento y observación. **Movimientos** muestra cada cambio de precio con el anterior, el nuevo y de dónde vino (ajuste, editar producto o importación) |
| Entradas de mercadería / inventario | **Inventario**: entradas del proveedor (con costo y precio de venta opcionales) y **Movimientos** de existencia por producto y fechas |
| Cierre de caja | **Caja**: abrir con fondo, entradas/salidas de efectivo, conteo por billetes y monedas, cierre impreso |
| Crédito / cuentas por cobrar | **Crédito**: clientes con límite y plazo, ventas a crédito, abonos, estado de cuenta y cobro por WhatsApp. Los saldos que venían de Moriah se pasan con **Pasar saldos de Moriah** |
| Apartados | **Ventas → Apartado**: se guarda la mercadería, el cliente abona y se entrega al terminar de pagar (filtro **Apartados**) |
| Facturas Emitidas | **Comprobantes**: tiquetes, facturas y notas de crédito por fechas, total facturado e IVA, filtro *Con problemas*, enviar de nuevo/consultar, XML y **Descargar en Excel** |

## Comparar con el estado de cuenta del banco

En vez de verificar los SINPE uno por uno con la app del banco:

- **Caja → Comparar con el banco…** y escoger el archivo que baja la página del banco (Excel `.xlsx`, `.csv`, o el `.xls` que bajan BN y BCR). El panel encuentra solo las columnas de fecha, créditos, documento y detalle.
- Junta cada pago **por verificar** con su crédito en el banco. **Seguro** (ya marcado): mismo monto y el número de comprobante o el teléfono del pago aparece en el banco. **Revise** (sin marcar): mismo monto, fecha cercana (3 días) y no hay otro igual con qué confundirlo.
- **Marcar** los deja verificados, igual que *Ya lo vi en el banco*. Abajo salen los pagos que **no aparecen en el banco** (no entregar esa mercadería) y los créditos del banco **sin pago anotado** en el panel.
- Con *Solo el administrador cobra*, lo hace quien cobra. Necesita internet.

## Cierre de caja

En la pestaña **Caja**, arriba:

1. **Abrir caja** al empezar el día con el **fondo** (el efectivo con que arranca la gaveta). Sugiere lo que se contó en el último cierre.
2. Durante el día, **Entrada o salida de efectivo** para lo que no es una venta: pago a un proveedor, retiro para depositar, cambio que se trae. Cada una con su motivo.
3. El panel va mostrando las ventas del turno, lo recibido en efectivo, SINPE (y cuánto falta verificar), tarjeta, **cheques** (aparte: no se cuentan con el efectivo) y **el efectivo que debería haber**: fondo + efectivo + entradas − salidas. Los abonos de crédito en efectivo también cuentan. Lo *abonado en Moriah* no entra en la caja.
4. **Cerrar caja:** se cuentan los billetes y monedas (o se escribe el total) y el panel dice si **cuadra, sobra o falta**. Avisa si quedan SINPE sin verificar y recuerda comparar la tarjeta con el cierre del datáfono.
5. Al cerrar, el resumen queda **congelado** (no cambia aunque después se registre algo) y se puede **imprimir** en el mismo papel de los recibos, con línea para firma. En **Cierres anteriores** están los últimos con su sobrante o faltante, y se pueden volver a imprimir.

Solo puede haber una caja abierta. Abrir y cerrar necesita internet.

## Crédito a clientes

- **Crédito → Nuevo cliente:** nombre, teléfono, cédula (opcional), **límite** (vacío = sin límite) y **plazo** en días (30 si no se cambia). Se puede desactivar el crédito de un cliente sin borrarlo.
- **Venta a crédito:** en la venta, **Crédito** y escoger el cliente (por nombre, cédula o teléfono). El panel muestra cuánto debe, el límite y cuándo vence esa venta (fecha de la venta + plazo). **No deja guardar si pasa el límite** y avisa si el cliente tiene algo vencido. La base lo revisa otra vez al guardar.
- **Abonos:** en el cliente, **Registrar abono**. Se reparte solo: primero se paga la venta que vence primero. Cada parte queda como un pago de esa venta, así el saldo, la Caja SINPE y los reportes funcionan igual. Si es SINPE pide el comprobante y queda *Por verificar* hasta tocar **Ya lo vi en el banco**. Un abono mal registrado se **anula** y vuelve a quedar como deuda.
- **Estado de cuenta:** ventas pendientes con saldo y vencimiento (en rojo las vencidas, en amarillo las que vencen en 5 días o menos). **Cobrar por WhatsApp** manda el saldo, el detalle y el número SINPE.
- La pestaña **Crédito** muestra lo que hay por cobrar, lo vencido y cuántos clientes están atrasados (número en la pestaña).
- Con la facturación electrónica encendida, el tiquete o la factura de una venta a crédito sale con condición *crédito* y el plazo hasta el vencimiento.
- Las ventas a crédito necesitan internet. Sin internet se puede vender de contado como siempre.

## Pasar de Moriah: saldos de crédito y apartados

Necesita `supabase/v18_cheque_saldos_apartados.sql` (después de v17).

**Saldos de crédito (lo que los clientes debían en Moriah).** Solo el administrador.
1. En Moriah, sacar el reporte de **cuentas por cobrar** (el saldo de cada factura, o de cada cliente) y exportarlo a Excel.
2. **Crédito → Pasar saldos de Moriah** → subir el archivo tal cual. Se buscan solas las columnas de cliente, cédula, teléfono, documento, fecha, vencimiento y saldo; se saltan los totales, las facturas en cero y los saldos a favor. Si el reporte viene agrupado por cliente (el nombre arriba y las facturas debajo), también sirve.
3. Revisar la lista (cada fila dice si el cliente es nuevo o si se suma a uno que ya existe) y tocar **Pasar saldos**. También se pueden agregar uno por uno con **Agregar un saldo a mano**.
- Cada saldo queda en la cuenta del cliente como una deuda a crédito, con la fecha y el vencimiento de Moriah (sin vencimiento: fecha + plazo del cliente). Los abonos lo rebajan como a cualquier venta a crédito.
- **No cuenta** como venta del mes, ni en la caja, ni en los reportes, y no se le hace factura electrónica (ya se facturó en Moriah). No sale en la lista de **Ventas**; está en **Crédito**.
- Si se sube el mismo archivo dos veces, lo que ya se pasó **no se repite** (se reconoce por cliente + documento).
- Conviene pasarlos el mismo día que se deja de usar Moriah, con el reporte de ese día.

**Apartados.**
- En la venta, **Apartado** (al lado de Contado y Crédito) y la fecha hasta la que se le guarda (un mes si no se cambia; máximo un año). Pide el teléfono del cliente.
- El cliente va abonando como en cualquier venta (cuadro **Cobrar** de la venta). El panel muestra lo abonado y lo que falta; si se pasa la fecha lo marca en rojo.
- **No se puede entregar** hasta que esté pagado y verificado completo. Al terminar de pagar sale en **Pagadas sin entregar**.
- En **Ventas** está el filtro **Apartados** (con el número de los que ya se pasaron de la fecha) y la cifra de lo que falta cobrar en apartados. El recibo dice hasta cuándo se le guarda.
- Si el cliente se arrepiente: quitarle el apartado (Contado) o anular la venta.
- **Apartados que venían de Moriah:** hacer la venta aquí con los productos, ponerla como apartado y registrar lo que ya había abonado con la forma de pago **Abonado en Moriah** (solo el administrador). Eso rebaja lo que debe pero no entra en la caja de hoy ni en los reportes.

**Cheques.** Forma de pago **Cheque** en ventas y abonos de crédito: pide el número del cheque y queda *por verificar* hasta que el banco lo pague. En la caja sale aparte del efectivo. En la factura electrónica va como medio de pago *cheque*.

## Inventario (existencias)

- **Venta guardada** en el panel, pedido de la página o venta sin internet: baja la existencia de cada producto.
- **Venta anulada o borrada, o producto quitado de una venta:** la existencia vuelve.
- **Inventario → Entrada de mercadería:** cuando llega mercadería del proveedor. Se buscan los productos (sirve el lector; pasar el mismo código dos veces suma 1) y se pone cuántos entran. El costo unitario y el precio de venta nuevo son opcionales. Una entrada mal hecha se **anula** y se resta lo que había sumado.
- **Inventario → Movimientos:** cada subida o bajada con su motivo (venta, anulación, entrada, edición, importación), lo que queda y la referencia (la venta se abre con un clic). Se filtra por producto y fechas. También desde **Productos → Editar → Ver movimientos de inventario**.
- Si la existencia llega a 0, el producto queda **agotado** en la tienda. Si vuelve a haber, deja de estarlo.
- **En una venta no se puede poner más de lo que hay:** el buscador no deja agregar más y la cantidad se corrige sola al máximo. Al guardar se revisa otra vez contra la existencia del momento, por si otra compu vendió. Si el conteo está mal, corríjalo en Productos o registre la entrada de mercadería.
- **Menos de 10:** el panel avisa *“Ya casi no quedan”* al agregarlo y el renglón muestra cuántos quedan después de esa venta (o *“Es lo último que hay”*).
- Los pedidos de la página y las ventas sin internet no se bloquean en la base (para no perder un pedido); la revisión es del panel.
- Solo se lleva existencia de los productos que la tienen: los de Moriah, los que reciben una entrada o los que se cuentan.
- **Inventario → Salida o conteo** (con v21):
  - **Sale mercadería:** dañada o quebrada, perdida o robada, usada en el almacén, vencida o devuelta al proveedor. Se resta de la existencia con su motivo.
  - **Conteo físico:** se escribe lo que hay en el estante y la existencia queda en eso; se ve cuánto faltaba o sobraba y cuánto vale al costo. Sirve también para empezar a llevar existencia de un producto.
  - Se ven en **Inventario → Salidas y conteos**, con sus productos. Uno mal hecho se **anula** y la existencia vuelve a como estaba.
  - Sin v21, el conteo se corrige en **Productos → Editar → Existencia** (queda como "Editado en Productos").

**Mientras se usen Moriah y el panel a la vez:** Moriah no sabe lo que vende el panel, ni el panel lo que vende Moriah. Mientras Moriah sea el principal, importe su Excel con **Actualizar existencias desde el archivo** marcado. El día que el panel pase a ser el principal, haga un conteo, importe una última vez y desde entonces importe con esa casilla **sin marcar**, para no pisar lo que lleva el panel.

## Cobros del día

**Crédito → Cobros del día** (el número dice cuántos faltan): clientes con saldo **vencido** o que **vence en los próximos 3 días** (se puede cambiar a 0 o 7). **WhatsApp** abre el mensaje listo con el saldo, lo vencido, los intereses (si están encendidos) y el SINPE. Queda anotado en esa compu que se le avisó y pasa a *Ya avisados* por 3 días, para no escribirle todos los días. Pide la misma autorización que el estado de cuenta.

## Etiquetas de precio

**Productos → Etiquetas:** buscar los productos (sirve el lector), poner cuántas de cada uno y **Imprimir**. Cada etiqueta lleva el nombre, el precio (con la oferta si está vigente) y el **código de barras** del código del producto, así el lector lo agrega directo a la venta. Papel: **hoja carta** de 30 etiquetas (3 × 10, tipo Avery 5160) o **impresora de etiquetas** de 50 × 25 mm. Los productos sin código salen sin barras.

## CABYS de los productos

Para facturar, cada producto necesita su **CABYS** (el código de Hacienda que dice qué es y qué IVA lleva).

- **Productos → Sin CABYS:** los que están a la venta y no lo tienen.
- **Productos → Poner CABYS:** va uno por uno, empezando por los más vendidos. Para cada producto muestra:
  - **Parecidos que ya tienen CABYS:** productos del mismo almacén con nombre parecido (útil para la misma familia: láminas, tubos, clavos…).
  - **Buscar en el catálogo de Hacienda:** busca por palabras (*qué es*, no la marca) o por el código de 13 números, con su IVA.
  - Al escoger uno se puede poner **el mismo CABYS a los parecidos** que todavía no tienen (se marcan solos los más parecidos; revíselos).
  - El IVA del producto se pone según el CABYS. Si sale **0 %**, revíselo a mano.
- En **Productos → Editar** también está el campo **CABYS** con **Buscar en Hacienda**.
- **Al facturar una venta:** si algún producto no tiene CABYS, se abre ahí mismo para escogerlo; queda guardado en el producto y la factura sigue sola. (Solo con internet y con permiso de productos; si el empleado no tiene ese permiso, le avisa que se lo pida al administrador.)
- Al importar el Excel de Moriah, el CABYS viene de la columna *Codigo Cabys*; si en Moriah está vacío, queda sin CABYS.

Necesita la función `facturar` publicada otra vez (la búsqueda en Hacienda pasa por ella).

## Paquete del mes para el contador

**Reportes → Paquete del mes para el contador:** se escoge el mes (sale el mes pasado) y baja un ZIP con:

- **`contador-AAAA-MM.xlsx`**, con estas hojas:
  - **Resumen IVA:** ventas por tarifa (base e IVA) de los comprobantes **aceptados** por Hacienda, ya restadas las notas de crédito; compras por tarifa de las facturas de proveedores (sin las rechazadas); IVA acreditable según lo contestado a Hacienda; la resta como referencia; avisos de comprobantes rechazados o sin respuesta, facturas sin contestar y entradas sin factura; cobros del mes por medio de pago.
  - **Ventas:** cada tiquete, factura y nota de crédito del mes, con base e IVA por tarifa, estado en Hacienda y si cuenta o no.
  - **Compras:** cada factura de proveedor con base e IVA por tarifa (leído de su XML), en colones aunque venga en dólares, la respuesta del almacén y el IVA acreditable.
  - **Clientes** y **Proveedores:** totales del mes por cédula (para la declaración informativa).
  - **Entradas sin factura:** mercadería que entró sin factura electrónica (no da crédito de IVA).
  - **Por cobrar**, **Por pagar** e **Inventario** valorizado al costo, al momento de descargar (para el cierre del año, descárguelo el 31 de diciembre).
- **`emitidos/`** y **`recibidos/`**: los XML del mes con las respuestas de Hacienda (se puede desmarcar *Incluir los XML*).

Es una ayuda: el contador revisa y presenta la declaración. Si la facturación está en **Pruebas**, el paquete lo dice.

Para darle acceso al contador: **Usuarios → Agregar** con la plantilla **Contador** (solo el permiso *Reportes*).

## Compras y proveedores (v21)

Pestaña **Compras** (administrador o empleado con permiso *Compras y proveedores*):

- **Entrada de mercadería** (Inventario): ahora se escoge el **proveedor** de la lista (si es nuevo, se agrega solo al guardar) y si se pagó **de contado** o **a crédito**. A crédito se pone el **total de la factura** (con IVA) y el **vencimiento**, que sale solo con los días de crédito del proveedor.
- **Por pagar:** lo que se le debe a cada proveedor, con las facturas vencidas en rojo y las que vencen en 5 días en amarillo. **Pagar** anota el pago (transferencia, SINPE, efectivo, cheque…); si es en efectivo, puede salir de la caja abierta y queda como salida en el cierre. Se puede pagar por partes.
- **Pagos hechos:** todos los pagos; uno mal anotado se **anula** (vuelve a quedar la deuda y, si salió de la caja, el efectivo vuelve a la caja abierta).
- **Proveedores:** nombre, cédula, teléfono, vendedor y días de crédito. Se ve cuánto se le debe a cada uno.
- Una compra con pagos no se puede anular: primero se anulan los pagos.

**Facturas recibidas (las facturas electrónicas de los proveedores):**

1. El proveedor manda al correo dos XML: la factura y la respuesta de Hacienda. En **Compras → Subir factura del proveedor (XML)** se escoge el de la **factura** (se pueden escoger varios). El panel lee el proveedor, el total, el IVA y los productos; si el proveedor no existe, lo crea.
2. **Aceptar o rechazar:** se le contesta a Hacienda (*mensaje de receptor*): **Aceptar**, **Aceptar en parte** (con el motivo) o **Rechazar** (con el motivo). Al aceptar se escoge cómo cuenta el IVA; para mercadería que se vende es *“Da crédito de IVA completo”*. Si tiene dudas, pregúntele al contador. Hace falta la facturación electrónica configurada (no hace falta tener encendido *Facturar desde el panel*).
3. **Hacer la entrada:** arma la entrada de mercadería con los datos de la factura. Cada línea se une con el producto que tenga el **mismo código** (o el mismo CABYS, si solo hay uno); las que no se unen salen en rojo para buscarlas a mano. Una factura solo puede tener una entrada.

**Compras a un proveedor (v39):** en **Compras → Proveedores → Compras** sale todo lo que se le ha comprado a ese proveedor en las fechas que escoja (de una vez, el último año):
- **Facturas:** cada compra con su estado (*De contado*, *Pagada*, *Por pagar*, *Vence pronto* en amarillo, *Vencida* en rojo), sus líneas y sus pagos. Desde ahí mismo se **paga**.
- **Todas las líneas:** cada producto comprado con fecha, factura, cantidad, costo y cuánto hay hoy (en rojo si está agotado).
- **Buscar producto** filtra las dos vistas. **Descargar Excel** baja todas las líneas.
- Lo que se compró antes en Moriah no está aquí: arranca con las entradas que se hagan en el panel.

**Órdenes de compra (v39):** el pedido que se le hace al proveedor.
1. **Compras → Nueva orden de compra** (o desde las compras de un proveedor): se escoge el proveedor y se agregan los productos con la cantidad y un costo aproximado. **Agregar lo que se le compra a este proveedor y está agotado** trae solo los productos que se le compraron en los últimos 2 años y hoy están en 0, con la cantidad de la última compra.
2. **Imprimir** o **WhatsApp** (al teléfono del proveedor; si no tiene, se escoge el contacto). La orden queda marcada como mandada.
3. Cuando llega la mercadería: **Hacer la entrada** abre la entrada de mercadería con los productos de la orden. Se corrigen cantidades y costos con la factura y se quita lo que no llegó. Al guardar, la orden queda **Recibida**. Si después se anula esa entrada, la orden vuelve a *Pendiente*.
4. La orden no cambia el inventario ni lo que se le debe al proveedor: eso pasa con la entrada.

**Comprobantes rechazados por Hacienda (v40):** un comprobante rechazado **no tiene validez** (no hace falta nota de crédito), pero la venta queda sin comprobante hasta que se haga el de reemplazo.
- En la venta, el rechazado sale en rojo con **Por qué** (los errores que mandó Hacienda, uno por renglón) y **Qué hacer** (por ejemplo: revisar el CABYS del producto, los datos del cliente o la actividad económica). El XML de respuesta se baja con **XML**.
- Se corrige lo que dice el motivo y se toca **Emitir tiquete de reemplazo** o **Emitir factura de reemplazo** (con la factura se pueden corregir los datos del cliente). El nuevo sale con otro número y cita al rechazado en *Información de referencia* (tipo 10, código 16), como pide Hacienda desde el 1 de noviembre de 2026.
- Una **nota de crédito** rechazada se reemplaza igual: con **Anular con nota de crédito** de nuevo o, en una devolución, con **Hacer la nota de crédito de reemplazo**.
- Arriba de **Pedidos y ventas** sale un aviso rojo con todos los comprobantes rechazados que todavía no tienen reemplazo; al tocarlos abre la venta.

**Atajos del teclado:** en el panel (programa de escritorio o navegador de la compu), botón **Atajos** arriba.
- En cualquier pestaña: **F1** nueva venta · **F2** buscar · **F3** nuevo (cliente, producto, entrada, orden… según la pestaña) · **F4** Caja · **F6** Ventas · **F7** Productos · **F8** Inventario · **F9** Compras.
- Con una venta abierta: **F2** agregar producto · **F3** cliente · **F4** cobrar (Enter cobra) · **F6** crédito · **F7** tiquete · **F8** factura · **F9** imprimir · **Esc** cerrar.
- En las demás ventanas: **F2** buscar producto · **F4** guardar.
- F5 sigue recargando; F10 no se usa (en Windows abre el menú del programa).

**Interés por mora (v41):** viene **apagado**. Un administrador lo enciende en **Datos del negocio → Interés por mora**, con el **porcentaje mensual** y los **días de gracia** después del vencimiento.
- Se calcula **interés simple, día por día, sobre lo que se debe vencido**. Cada abono baja la base desde el día en que se hizo. Ejemplo con 4 % mensual: ₡100 000 vencidos hace 90 días = ₡12 000; si a los 60 días abonó ₡50 000 = ₡8 000 + ₡2 000 = ₡10 000.
- Sale en **Crédito** (total y por cliente), en la cuenta del cliente (por venta, con los días de atraso) y en el mensaje de **Cobrar por WhatsApp**.
- **Solo se muestra: no cambia lo que debe el cliente** ni se factura. El panel avisa si el porcentaje pasa la tasa máxima del Banco Central (36,48 % anual en el 2.º semestre de 2026). El porcentaje lo debe confirmar la contadora.

## Lista para dejar Moriah (v21)

**Datos del negocio → Lista para dejar Moriah → Revisar ahora.** El panel revisa solo: archivos SQL, administrador y empleados, permisos delicados sin código del celular, datos del negocio, productos sin precio, sin CABYS o sin existencia, saldos de crédito, si ya se cerró una caja, la facturación (emisor, un comprobante aceptado, producción), comprobantes sin terminar, facturas de proveedores sin contestar, compras vencidas y el último respaldo. Lo que no se puede revisar solo (apagar registros nuevos, revocar la llave secreta, impresora, prueba con Marvin, importar Moriah el día del cambio, credenciales de producción, contador) sale como casillas para marcar a mano.

## Inventario desde Moriah

0. **Solo la primera vez:** a los productos que ya están en la página con foto, ponerles el código que tienen en Moriah (**Productos → Editar → Código**). Así la importación los actualiza en vez de crear otro igual sin foto. Si ya se importó y quedó repetido: borrar el que vino de Moriah y poner su código en el que tiene foto.
1. En Moriah, exportar el inventario a Excel (el archivo trae *Tip-Cod*, *Codigo*, *Codigo Cabys*, el nombre, *Unidad*, *Precio* y *Exist 1*).
2. Panel → **Productos → Importar de Excel** → escoger ese archivo tal cual, sin arreglarlo. El panel lo reconoce solo y muestra una vista previa antes de importar.
3. **Productos nuevos:** se crean con su código, precio y existencia. Como Moriah no usa categorías, se les pone una según el nombre (Electricidad, Fontanería, Pesca…). Se puede cambiar después en cada producto.
4. **Productos que ya existen** (mismo código): se actualizan precio, existencia y agotado. No se tocan el nombre, la foto, la descripción, la categoría ni si se muestra o no en la tienda: lo que se arregló en el panel se respeta.
5. Existencia 0 o menos → **agotado** (se ve en la tienda, pero al final y marcado). Precio 0 → **a consultar**.
6. Se salta: productos con "(prueba)" en el nombre y códigos repetidos dentro del archivo.
7. Con `v15_mas_vendidos.sql` corrido, también se anota lo vendido de cada producto (columna *Monto V*). No se publica: solo sirve para ordenar en el panel.

Para tener precios y existencias al día, repetir la importación cada semana (o cuando cambien precios en Moriah). La existencia **no** se publica en la tienda: solo la ve el panel.

Con miles de productos, la tienda muestra 48 a la vez con **Ver más productos**, y el buscador encuentra por nombre o por código de barras. En una venta del panel, el producto se agrega escribiendo parte del nombre o el código (sirve el lector de código de barras: lee y da Enter).

## Preguntas de clientes

En la tienda, la sección **¿Tiene una pregunta?** (y el enlace *Dejar una pregunta sobre este producto* en cada ficha) guarda nombre, teléfono, asunto y la pregunta. Llegan a la pestaña **Preguntas** del panel y, si están encendidos, por Telegram. **Responder por WhatsApp** abre el chat del cliente con su pregunta y la marca como respondida. Freno de spam: 5 preguntas por teléfono al día y 30 en total cada 10 minutos.

## Respaldo

**Datos del negocio → Respaldo en esta compu → Descargar respaldo.** Baja un ZIP con todas las tablas (cada una en CSV para Excel, y `respaldo.json` con todo junto) y, si se marca la casilla, las fotos de comprobantes y productos. No incluye contraseñas ni el token de Telegram. Hacerlo al menos una vez al mes y guardar una copia fuera de la compu (USB o Drive). El panel avisa cuando ya pasaron 30 días.

## Bitácora y usuarios

- **Pestaña Bitácora:** todo lo que se hace en el panel, del más nuevo al más viejo, por día. Dice **quién** (el nombre del usuario), **qué** (producto, venta, cliente, caja…) y **qué cambió**: "Precio: ₡7 900 → ₡8 200". Si vino de una importación de Excel o de un ajuste de precios, también lo dice.
- Filtros: por persona, por fechas, por tipo (ventas y pagos, **ventas borradas o anuladas**, productos y precios, clientes y crédito, caja e inventario, configuración) y buscador por producto, cliente o motivo.
- Nadie la puede editar ni borrar desde el panel. Va en el respaldo.
- No anota cada cambio de existencia (para eso está *Inventario → Movimientos*) ni los totales que el sistema recalcula solo.
- **Datos del negocio → Usuarios del panel:** el nombre de cada uno (el que sale en la bitácora), con qué entra, el rol y su último ingreso. Solo un **administrador** cambia roles; siempre queda al menos uno.

## Usuarios y permisos (v17)

**Dos tipos de usuario:**
- **Administrador** (el dueño, y usted para soporte): entra con **correo + contraseña + código del autenticador**. Puede todo: datos del negocio, usuarios, bitácora, respaldo, borrar ventas.
- **Empleado** (Marvin, Thomas…): entra con **usuario + contraseña** (por ejemplo `marvin`) y solo ve lo que el administrador le marque. Si se le marca **Pide el código del autenticador**, también tiene que usar la app del celular.

**Lo que se le puede marcar a un empleado:**

| Casilla | Qué puede |
|---|---|
| Ventas y cobros | Hacer ventas, cobrar, verificar SINPE, tiquete/factura electrónica |
| Anular ventas | Anular ventas y pagos (con nota de crédito si hace falta) |
| Caja | Abrir, mover y cerrar la caja |
| Crédito y abonos | Clientes, ventas a crédito, abonos |
| Inventario (entradas) | Entradas de mercadería, salidas y conteos |
| Productos y fotos | Crear y editar productos, categorías y fotos |
| Cambiar precios | Precios en el producto, ajuste de precios, importar el Excel de Moriah (con *Productos*). Sin esta casilla, en una venta no se puede bajar el precio de un producto del catálogo |
| Reportes | Reportes y comprobantes emitidos |
| Preguntas de clientes | Contestar preguntas de la tienda |
| Compras y proveedores | Proveedores, pagos a proveedores y facturas recibidas (aceptar o rechazar ante Hacienda) |

Botones rápidos: **Caja** (ventas, caja y crédito) e **Inventario** (inventario y productos). Todo esto lo revisa la base de datos, no solo el panel: aunque alguien sepa de sistemas, no se puede saltar los permisos. Todo lo que hace cada uno queda en la bitácora con su nombre.

**Puesta en marcha (una sola vez):**
1. Correr `supabase/v17_permisos.sql` (después de v16).
2. Publicar la función **usuarios**: Supabase → **Edge Functions → Deploy a new function → Via Editor** → nombre `usuarios` → pegar todo `supabase/functions/usuarios/index.ts` → **Deploy**. No lleva secretos (Supabase ya le da sus llaves). Si ya existe el secreto `PANEL_ORIGENES` de la facturación, sirve igual.
3. **Don Roberto como administrador:** Supabase → **Authentication → Users → Add user** con **su correo** y una contraseña (*Auto Confirm*), y en el SQL Editor el paso "Registrar al administrador" con su correo. La primera vez que entre, el panel le pide configurar el autenticador en su celular.
4. Don Roberto (o usted) entra al panel → **Datos del negocio → Usuarios del panel → Agregar empleado**: nombre, usuario (minúscula, sin espacios), contraseña (*Inventar contraseña* da una fácil de dictar) y las casillas. Se la da en persona.

**Después:** en la misma pantalla se cambia el nombre, los permisos, la contraseña o el usuario, y se **desactiva** a alguien (ya no puede entrar, pero lo que hizo queda en la bitácora). Si un empleado olvida la contraseña, el administrador le pone otra. El administrador cambia la suya desde Supabase o con "olvidé la contraseña" en su correo.

Por dentro, el usuario `marvin` es la cuenta `marvin@usuarios.lacampina.local` (no recibe correos). Si Supabase no aceptara ese correo al crear empleados, ponga en la función `usuarios` el secreto `DOMINIO_PERSONAL` con un dominio propio y el mismo valor en `assets/js/config.js` (`DOMINIO_PERSONAL`).

**Ventas: anular, no borrar.**
- *Anular venta* pide el motivo y la venta queda marcada como anulada (con lo que tenía). Si tiene pagos, primero se anulan los pagos.
- Si la venta tiene **tiquete o factura electrónica**, al anularla el panel emite primero la **nota de crédito** ante Hacienda y después anula la venta. Si Hacienda todavía no aceptó el comprobante, hay que esperar.
- *Borrar venta* solo le sale al **administrador**, y solo en ventas sin pagos, sin comprobante electrónico y sin datos de factura (por ejemplo, una venta repetida por error). Pide el motivo y queda en la bitácora con todos sus productos.

## Fotos de los productos (buscar en Google y pegar)

**Productos → Fotos** muestra los productos sin foto, empezando por los **más vendidos** (necesita `v15_mas_vendidos.sql` y haber importado el inventario de Moriah). Arriba dice cuántos de los 150 más vendidos ya tienen foto.

1. En el producto marcado (borde amarillo), **Buscar en Google**: abre otra pestaña con fotos de ese producto.
2. Abrir la foto que sirva y, sobre la **foto grande**, clic derecho → **Copiar imagen**. (Copiarla desde la cuadrícula da una foto chica; el panel avisa si pasa.)
3. Volver al panel y **Ctrl + V**. La foto se sube y queda marcado el siguiente, sin esperar a que termine.

Si la foto es de catálogo (fondo blanco), el panel le quita los bordes y la centra en un cuadro blanco, para que todas se vean parejas en la tienda. Una foto tomada en el almacén se deja como viene. Para cambiar una foto: tocar el producto y pegar otra. También se puede escoger un **Archivo** de la compu o arrastrarlo encima.

Ojo: las fotos de Google son de otros (fábricas y tiendas). Mejor usar las de la marca del producto, no las de otra ferretería, y con el tiempo cambiarlas por fotos propias.

## Espacio de fotos

- Las fotos no van en la base de datos sino en el almacenamiento de archivos (1 GB en el plan gratis). Cada comprobante se achica antes de subirse (1200 px, WebP): pesa unos 100–150 KB.
- **Fotos de productos:** el panel las sube en dos tamaños, 800 px para la ficha del producto y 400 px para las listas (tienda y panel), en WebP. Juntas pesan unos 60–120 KB, así la tienda carga rápido con datos móviles y caben miles de productos con foto. Al cambiar o borrar la foto se borran las dos. Las fotos subidas antes siguen sirviendo igual (un solo tamaño); si se quieren más livianas, basta con volver a subirlas.
- **Datos del negocio → Espacio de fotos** muestra cuánto se ha usado; se pone rojo al pasar del 80 %.
- **Limpiar comprobantes viejos:** escoja de hace cuántos meses → *Buscar fotos viejas* → **1. Descargar ZIP** (guárdelo) → **2. Borrar del sistema**. Solo se pueden borrar fotos de ventas ya pagadas, entregadas o anuladas de hace más de 3 meses; el pago queda registrado con monto, número de comprobante y fecha.

## Sin internet

- **Tienda:** la página y el catálogo abren aunque no haya señal (con los precios de la última visita). Si el cliente envía el pedido sin internet, queda guardado en su teléfono y se manda solo cuando vuelve la conexión; ahí recibe su código.
- **Panel:** si se va el internet (aunque el router siga prendido), arriba sale una banda negra y se sigue trabajando. Todo queda en la compu y se **manda solo, en orden**, cuando vuelve la conexión. Con v19:
  - **Ventas nuevas** de contado, **a crédito** (revisa el límite con lo último que se bajó) o **apartadas**, con sus pagos y el recibo impreso (número temporal `SIN-0001`; el código real llega al enviarla).
  - **Comprobante electrónico sin internet** (tiquete o factura) con su clave de 50 dígitos: ver **FACTURACION.md → Sin internet**.
  - En ventas que ya existían (las abiertas se copian solas a la compu cada 10 minutos): **cobrar**, marcar **visto en el banco**, **entregar** y **anular** (si tiene comprobante, la nota de crédito se hace sola al volver la señal).
  - **Abonos** de crédito y marcarlos vistos en el banco. El saldo del cliente se ve con lo pendiente ya rebajado.
  - **Caja:** abrir, entradas y salidas, y **cerrar** con el conteo. Sin internet las cifras son aproximadas (la última copia más lo hecho en la compu); al volver la señal se guardan con la hora real y el cuadre exacto queda en **Cierres anteriores**.
- **Ver pendientes** (en la banda) lista todo lo que falta enviar, con lo que no se pudo enviar en rojo y el motivo: se corrige y se toca **Intentar otra vez**, o se descarta. Nada se repite si un envío se corta a medio camino.
- Lo que sigue necesitando internet: editar productos de una venta ya enviada, pasarla a crédito o apartado, anular pagos o abonos, inventario, productos, reportes, bitácora y usuarios.
- Para abrir el panel sin internet, en esa compu se tuvo que entrar con internet (contraseña + código) en los **últimos 3 días**. Ojo: sin internet no se puede saber si a un empleado lo desactivaron; esa compu lo deja entrar hasta que vuelva la conexión.
- **Salir** borra de la compu la copia de ventas y clientes; lo que falta enviar no se borra.
- **Recomendado:** un celular con datos para compartir internet (hotspot). Si el internet del almacén se cae por mucho tiempo, conecte la compu un rato para que todo se envíe (los comprobantes tienen 2 días hábiles).

**Rutina diaria:** Caja SINPE → comparar el total con la app del banco → verificar uno por uno → no entregar lo que esté *Por verificar*. Fin de mes: **Descargar mes (CSV)**.

---

## Publicar cambios (Windows CMD)
```cmd
git clone https://github.com/JohanCubillo/almacen-la-campina.git
cd almacen-la-campina
git add .
git commit -m "cambio"
git push
```
GitHub Pages actualiza en 1–2 minutos. Probar local: `python -m http.server 8080`.

**Google:** el sitio ya está abierto a Google (`index, follow`); ver **GOOGLE-Y-DOMINIO.md**.

## Estructura
```
index.html, pedido.html, admin.html
assets/css/        styles.css (tienda), pedido.css, admin.css
assets/js/         config.js (URL + publishable key, utilidades), app.js, pedido.js, admin.js, xlsx-mini.js (Excel sin librerías)
assets/productos/  fotos de productos (WebP 800×800)
assets/vendor/     supabase-js 2.119.2 (local, sin CDN)
assets/fonts/      Barlow / Barlow Condensed (OFL)
assets/img/        logo, íconos de la app, og.jpg (imagen para compartir)
supabase/          schema.sql, v4_mejoras.sql, productos_iniciales.sql, precios_aproximados.sql, v4_datos.sql, v5_sin_internet.sql, v6_espacio.sql, v7_monto_completo.sql, v8_consultas.sql, v9_inventario.sql, v10_facturacion.sql, v11_precios.sql, v12_inventario.sql, v13_credito.sql, v14_caja.sql, v15_mas_vendidos.sql, v16_bitacora.sql, v17_permisos.sql, v18_cheque_saldos_apartados.sql, v19_sin_internet.sql, v20_actividad_caecr.sql, v21_compras_ajustes.sql
supabase/functions/facturar/   función que firma y envía los comprobantes a Hacienda
supabase/functions/copia/      función que le entrega la copia a la compu servidor
escritorio/        programa de Windows (main.js; copia.js = copia local de la compu servidor)
herramientas/      prueba de facturación en la compu (prueba-hacienda.mjs)
sw.js              copia de la página para abrirla sin internet
panel.webmanifest  app instalable del panel
SEGURIDAD.md, FACTURACION.md, GOOGLE-Y-DOMINIO.md
```

## Pendiente con el dueño
- Confirmar precios de las láminas (vienen de anuncios, + IVA) y poner precio a los demás.
- Número SINPE, titular y horario.
- Logo original en buena resolución.
- Google: enviar `sitemap.xml` en Search Console (ver **GOOGLE-Y-DOMINIO.md**).
- Zonas y precios de envío, y si quiere avisos por Telegram.
- Medidas reales de las láminas que vende (largo y ancho útil) para afinar la calculadora.

### Cobrar una venta

En la venta sale el cuadro **Cobrar** mientras falte plata: se toca la forma de pago (Efectivo, SINPE, Tarjeta, Transferencia, Cheque), el monto ya viene con lo que falta y se toca **Cobrar ₡…**.

- **Efectivo**: “Paga con” calcula el vuelto (no se guarda). Queda verificado solo, sin preguntas.
- **Tarjeta**: queda verificado solo.
- **SINPE / transferencia / cheque**: pide el n.º de comprobante (evita usar el mismo dos veces) y la casilla “Ya lo vi en el banco”; sin marcar queda “por verificar”.
- Lo demás (pegar el mensaje del banco, teléfono, nombre, fecha, foto) está en **Más detalles**, para los pedidos de la web.
- Al cobrar, el panel lleva directo al botón de **Emitir tiquete**.
- **No hace falta guardar antes de cobrar**: en una venta nueva se agregan los productos y se toca **Cobrar**; el panel pregunta una vez y guarda la venta con el cobro.
- **Guardar para después** (tipo proforma) guarda la venta sin cobrar y cierra; queda en **Por cobrar**.
- La venta nueva trae “Cliente contado” escrito; si es otro cliente se escribe encima.
- Los **pedidos de la página** salen en azul (franja y etiqueta “Pedido de la página”). Solo ellos tienen “Enviar cobro por WhatsApp”, “Avisar que está listo”, la dirección de entrega y “Marcar como entregada” (este último también en los apartados). Cheque y “Abonado en Moriah” ya no salen al cobrar.
- Las preguntas y avisos del panel (“¿Cobrar la venta?”, motivos de anulación, etc.) salen en una ventana propia del panel, no en la ventanita gris del navegador.
- El cuadro viejo “Factura electrónica” (anotar a mano una factura hecha en otro sistema) ya no sale; solo se ve en ventas que ya tenían uno. Para facturar se usa “Comprobante electrónico” (Emitir tiquete / Emitir factura), que aparece al encender “Facturar desde el panel”.
- **Factura electrónica**: en la venta se toca **Emitir factura** y sale una ventanita con cédula, nombre y correo. Al escribir la cédula, el panel consulta el registro de Hacienda y llena el nombre y el tipo. Si la venta es a crédito, trae los datos del cliente.
- **Usuarios**: un administrador puede ponerle **contraseña nueva** a cualquier otra cuenta (empleado o administrador) y **reiniciar el autenticador** de otra persona que perdió o cambió el celular (al entrar escanea un QR nuevo). Nadie se lo hace a sí mismo: por eso conviene tener siempre dos administradores. Requiere volver a publicar la función `usuarios`.
- Imprimir el recibo es el ícono de impresora arriba, junto a la ✕; el encabezado se queda fijo al bajar. Un clic fuera de la ventana (o Esc) la cierra y, si hay algo sin guardar, pregunta antes.
- **Ventas en espera**: en una venta nueva con productos, **Poner en espera** la guarda un momento en esa compu y abre otra venta en blanco para atender al siguiente cliente. Arriba de la lista de ventas salen las fichas "En espera" (hasta 6); al tocar una, se retoma tal como estaba.
- **Precio 2 y descuento por cliente (v24)**: cada producto puede tener un **Precio 2** (mayoreo) y cada cliente de crédito un **tipo de precio** (1 o 2) y un **descuento general %**. En la venta, al escoger ese cliente los productos toman su precio solos (y vuelven al normal si se pasa a contado). Quien no tiene permiso de precios puede cobrar ese precio, el de oferta o el IVA rebajado de una exoneración, pero no menos. Correr `supabase/v24_precios_cliente.sql` (después del v22).
