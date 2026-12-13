=== RentaCuenta para WordPress ===
Contributors: rentacuenta
Tags: renta, codi, pagos, mexico, arrendador
Requires at least: 6.4
Tested up to: 6.8
Requires PHP: 8.0
Stable tag: 1.0.0
License: GPLv2 or later
License URI: https://www.gnu.org/licenses/gpl-2.0.html

Cobra la renta por CoDi® desde WordPress, deja que tus inquilinos paguen desde tu sitio y comparte su historial de renta con un banco o una financiera.

== Description ==

RentaCuenta cobra la renta en México por CoDi® (con Pey). Cada pago confirmado por el banco construye el puntaje de renta del inquilino (0 a 100), que puede compartir con un banco o una financiera. Este plugin conecta tu sitio de WordPress con el mismo servicio que usa la app de iOS.

**Para el arrendador (en el administrador de WordPress):**

* Conecta tu cuenta con tu celular y un código por SMS.
* Cobros del mes con su estado: Pagado, Pendiente o Atrasado.
* "Cobrar por CoDi®" envía la solicitud al celular del inquilino; "Mostrar QR" muestra un código para que lo escanee con la app de su banco. La pantalla se actualiza sola cuando el banco confirma el pago.
* Rentas: crea propiedades, inquilinos y rentas, y copia el enlace de pago de cada renta.
* Cuentas: registra tu CLABE (se valida el dígito verificador). Banxico puede tardar hasta 5 días hábiles en activarla para CoDi®.

**Para tus inquilinos (en tu sitio):**

* Shortcode `[rentacuenta_pagar]` o bloque "Pagar renta (RentaCuenta)": el inquilino abre la página con su enlace (`?t=...`), ve lo que debe y paga con "Pagar con CoDi®" o "Pagar con QR".
* Shortcode `[rentacuenta_reporte]`: muestra un reporte de historial de renta a partir del enlace que comparte el inquilino (`?r=...`). Prueba con `?r=ejemplo`.

**Seguridad y privacidad**

* El token de sesión del arrendador se guarda solo en el servidor de tu sitio y nunca se envía al navegador.
* Las acciones del administrador requieren permiso `manage_options` y nonces. Las llamadas públicas pasan por rutas REST de tu sitio, con nonce y límite de solicitudes por IP.
* El dinero llega directo a tu CLABE. El plugin no guarda fondos.
* Las páginas de pago y reporte no se guardan en caché ni se indexan.

**Modo prueba**

Cuando el servicio corre con un CoDi® simulado, el plugin muestra "Modo prueba" y un botón "Simular pago (prueba)" que no mueve dinero real.

**Servicio externo**

Este plugin envía datos a la API de RentaCuenta (por defecto https://rentacuenta.com/api) para iniciar sesión, listar y crear rentas, solicitar pagos CoDi® y mostrar reportes. Términos y privacidad: https://rentacuenta.com/privacidad

**Librería incluida**

qrcode-generator de Kazuhiko Arase, licencia MIT (assets/vendor/qrcode.js), para dibujar el código QR en el navegador.

== Installation ==

1. Sube la carpeta `rentacuenta` a `/wp-content/plugins/` o instálalo desde Plugins > Añadir nuevo.
2. Actívalo y abre RentaCuenta > Ajustes.
3. Pulsa "Conectar mi cuenta de arrendador", escribe tu celular y el código que recibes por SMS.
4. Registra tu CLABE en RentaCuenta > Cuentas y crea tu primera renta en RentaCuenta > Rentas.
5. Crea una página con `[rentacuenta_pagar]`, elígela en Ajustes y comparte el enlace de cada renta con tu inquilino.

== Frequently Asked Questions ==

= ¿Cuánto tarda en activarse mi CLABE? =

Después de registrarla, Banxico puede tardar hasta 5 días hábiles en activarla para CoDi®. Mientras tanto aparece "En activación".

= ¿Puedo probarlo sin mover dinero? =

Sí. En modo prueba aparece "Simular pago (prueba)" en la ventana de cobro.

= ¿Dónde está el token de mi cuenta? =

En la tabla de opciones de tu sitio (`rentacuenta_session_token`), sin autocarga. "Desconectar" lo cierra en el servicio y lo borra.

= El reporte o la página de pago no se actualizan =

Excluye esas páginas de tu plugin de caché. El plugin envía las cabeceras para no cachearlas.

== Changelog ==

= 1.0.0 =
* Primera versión: conexión de cuenta, Cobros, Rentas, Cuentas, página de pago del inquilino y reporte.

== Upgrade Notice ==

= 1.0.0 =
Primera versión.
