import type { Metadata } from "next";
import Link from "next/link";
import { SiteFooter, SiteHeader } from "../site-chrome";

export const metadata: Metadata = {
  title: "Aviso de privacidad",
  robots: { index: false, follow: false },
};

export default function Privacidad() {
  return (
    <>
      <SiteHeader />
      <main className="simple-page">
        <article className="wrap column legal">
          <h1>Aviso de privacidad</h1>
          <p className="lead">
            Este aviso explica qué datos personales recabamos en rentacuenta, para qué los usamos, con quién los
            compartimos y cómo ejercer tus derechos, conforme a la Ley Federal de Protección de Datos Personales en
            Posesión de los Particulares (LFPDPPP).
          </p>
          <p className="note">
            Versión preliminar del 2 de diciembre de 2026. Se publicará la versión final antes de abrir la app a más
            personas.
          </p>

          <h2>1. Responsable</h2>
          <p>
            Responsable del tratamiento: <strong>Bitten Development Agency LLC</strong>, con domicilio en{" "}
            <strong>101 North First Avenue, Suite 2325 #1367, Phoenix, AZ 85003, Estados Unidos</strong>. Para cualquier
            asunto sobre tus datos puedes escribir a <strong>soporte@rentacuenta.com</strong>.
          </p>

          <h2>2. Datos que recabamos</h2>
          <p>Según lo que usas, recabamos:</p>
          <ul>
            <li>
              <strong>Identificación y contacto:</strong> tu nombre y tu número de celular de 10 dígitos.
            </li>
            <li>
              <strong>Cuenta bancaria para cobrar:</strong> la CLABE de 18 dígitos que registras como arrendador y su
              estado ante CoDi® (por ejemplo, Activa o No válida).
            </li>
            <li>
              <strong>Datos de tus rentas:</strong> la propiedad, el monto de la renta, el día de pago, las fechas de
              inicio y término, y los datos de quien paga o cobra la renta.
            </li>
            <li>
              <strong>Pagos:</strong> las solicitudes de cobro CoDi®, su monto, su estado, la fecha de pago y los
              folios y claves de rastreo que devuelve el banco.
            </li>
            <li>
              <strong>Puntaje de renta e historial:</strong> el puntaje de 0 a 100 que calculamos a partir de tus pagos
              confirmados y los reportes que decides compartir.
            </li>
            <li>
              <strong>Dispositivo y sesión:</strong> la sesión de tu cuenta, la etiqueta de tu dispositivo y, si
              activas los avisos, el identificador que Apple asigna a tu iPhone para enviarte notificaciones.
            </li>
          </ul>
          <p>
            No recabamos datos sensibles. No guardamos el dinero de las rentas: el pago llega directo a la cuenta del
            arrendador a través de CoDi®.
          </p>

          <h2>3. Para qué usamos tus datos</h2>
          <p>
            <strong>Finalidades necesarias para el servicio:</strong> crear y proteger tu cuenta, verificar tu celular
            con un código por SMS, administrar tus rentas, generar solicitudes de cobro CoDi®, confirmar pagos, emitir
            recibos, calcular tu puntaje, enviarte avisos sobre tus rentas y atender tus solicitudes de soporte.
          </p>
          <p>
            <strong>Finalidades secundarias:</strong> por ahora no usamos tus datos para mercadotecnia ni para
            publicidad. Si en el futuro quisiéramos hacerlo, te pediríamos tu consentimiento antes y podrías negarte
            sin que eso afecte el servicio.
          </p>

          <h2>4. Con quién compartimos tus datos</h2>
          <ul>
            <li>
              <strong>Pey, proveedor de CoDi®:</strong> recibe tu celular, la CLABE del arrendador, el monto y los datos
              necesarios para enviar y confirmar cada solicitud de cobro.
            </li>
            <li>
              <strong>Amazon Web Services:</strong> aloja la plataforma y actúa como proveedor de infraestructura en
              nuestro nombre.
            </li>
            <li>
              <strong>Apple:</strong> si activas los avisos, recibe el identificador de tu iPhone y el texto de la
              notificación para entregarla.
            </li>
            <li>
              <strong>Un banco o una financiera a quien tú le compartes tu reporte:</strong> recibe el reporte de
              puntaje que creas con tu consentimiento, en el que no incluimos tu número de celular, los datos de tu
              arrendador ni los pagos declarados a mano.
            </li>
          </ul>
          <p>
            El arrendador nunca ve tu puntaje. No vendemos tus datos ni los compartimos con terceros para otros fines.
            Fuera de estos casos, solo los entregamos cuando la ley lo exige o cuando una autoridad competente lo pide
            por escrito.
          </p>

          <h2>5. Cómo proteges tus datos</h2>
          <p>
            Usamos medidas de seguridad administrativas, técnicas y físicas razonables. Los códigos SMS vencen a los 10
            minutos, las sesiones caducan y el acceso a tu CLABE solo lo tienes tú. Ningún sistema es infalible, así que
            si detectamos un incidente que afecte tus datos, te avisaremos por los medios de contacto que tengas
            registrados.
          </p>

          <h2>6. Cuánto tiempo los conservamos</h2>
          <p>
            Conservamos tus datos mientras tengas una cuenta activa. Después, guardamos los registros de pagos y
            recibos durante los plazos que exigen las leyes fiscales y financieras, y luego los eliminamos.
          </p>

          <h2>7. Tus derechos ARCO y cómo ejercerlos</h2>
          <p>
            Puedes pedir acceso a tus datos, rectificarlos, cancelarlos u oponerte a su tratamiento (derechos ARCO). También
            puedes revocar tu consentimiento y limitar el uso de tus datos. Para hacerlo, escribe a{" "}
            <strong>soporte@rentacuenta.com</strong> con tu nombre, tu celular, la solicitud concreta y, si la hay, la
            forma en que quieres recibir la respuesta. Responderemos en un plazo máximo de 20 días hábiles.
          </p>
          <p>
            Si consideras que tus derechos no fueron atendidos, puedes acudir a la autoridad competente en materia de
            protección de datos personales.
          </p>

          <h2>8. Cookies y rastreo</h2>
          <p>
            El sitio web no usa cookies de publicidad, ni herramientas de medición o rastreo, ni almacenamiento local
            de tu navegador.
          </p>

          <h2>9. Cambios a este aviso</h2>
          <p>
            Si cambiamos este aviso, publicaremos la versión nueva en esta página con la fecha de actualización. Si el
            cambio afecta las finalidades, te lo comunicaremos en la app antes de que aplique.
          </p>

          <div className="actions centered">
            <Link className="button secondary" href="/">
              Volver al inicio
            </Link>
          </div>
        </article>
      </main>
      <SiteFooter />
    </>
  );
}
