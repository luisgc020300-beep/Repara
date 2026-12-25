// apps/repara_hogar/lib/screens/guia_uso_screen.dart
//
// Guía de uso de REPARA Hogar, al día con todo lo que hace la app (CEO,
// 2026-12-23: «quiero que estén completas y con todo lo que hemos
// añadido»). Mismo estilo que la de Pro (repara_ui/guia_uso_widgets.dart):
// apartados plegables con frases cortas y preguntas frecuentes. Solo
// describe lo que existe en la app; nada de lo que aún no está hecho.
import 'package:flutter/material.dart';
import 'package:repara_ui/guia_uso_widgets.dart';

class GuiaUsoScreen extends StatelessWidget {
  const GuiaUsoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const GuiaUsoVista(
      titulo: 'Todo lo que hace REPARA Hogar',
      intro:
          'La memoria de tu vivienda: qué tiene tu casa, qué le ha pasado y '
          'con quién lo arreglaste. Aquí tienes cada parte de la app, '
          'explicada en pocas palabras.',
      secciones: [
        GuiaSeccion(
          icono: Icons.info_outline,
          titulo: 'Qué es REPARA Hogar',
          abierta: true,
          bloques: [
            GuiaParrafo(
              'Guarda en un solo sitio todo lo que tiene tu casa (caldera, '
              'electrodomésticos, muebles, instalaciones) y el historial de '
              'cada cosa: averías, reparaciones, revisiones, compras, '
              'garantías y documentos.',
            ),
            GuiaParrafo(
              'Tiene una app hermana, REPARA Pro, para fontaneros, '
              'electricistas y demás profesionales. Si tu profesional la usa, '
              'te manda el presupuesto, las citas y los documentos del '
              'trabajo dentro de Repara. Si no la usa, REPARA Hogar funciona '
              'igual: lo apuntas tú.',
            ),
            GuiaParrafo(
              'La app tiene tres pestañas abajo: Inicio, Casa y Contactos.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.dashboard_outlined,
          titulo: 'Inicio',
          bloques: [
            GuiaParrafo(
              'Arriba está tu vivienda: tócala para cambiar de vivienda si '
              'tienes varias. La campana abre tus avisos.',
            ),
            GuiaApartado(
              titulo: 'Las cuatro tarjetas',
              texto:
                  'Garantías (las que tienes en vigor), Revisiones (el '
                  'mantenimiento de tus cosas), En curso (trabajos abiertos) '
                  'y Citas (visitas pendientes de confirmar o próximas). '
                  'Toca cualquiera para ver el detalle.',
            ),
            GuiaApartado(
              titulo: 'El aviso',
              texto:
                  'Si una garantía está a punto de vencer o una revisión se '
                  'ha atrasado, sale un aviso con lo más urgente. Es un '
                  'recordatorio, nunca un bloqueo.',
            ),
            GuiaApartado(
              titulo: 'Tus accesos rápidos',
              texto:
                  'Expediente de la vivienda (todo el historial en PDF) y '
                  'Código de un profesional (para meter el código que te '
                  'mande tu profesional por WhatsApp).',
            ),
            GuiaApartado(
              titulo: 'El buscador y tus elementos',
              texto:
                  'Busca cualquier cosa de tu casa por su nombre. Debajo '
                  'tienes la lista de elementos.',
            ),
            GuiaApartado(
              titulo: 'El botón +',
              texto:
                  'Escanear una factura o documento (la IA rellena los '
                  'datos), añadir un elemento a mano o añadir un trabajo con '
                  'el código de un profesional.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.house_outlined,
          titulo: 'Casa, habitaciones y elementos',
          bloques: [
            GuiaParrafo(
              'La pestaña Casa ordena tus elementos por habitaciones: salón, '
              'cocina, baño… Puedes crear, renombrar y borrar habitaciones.',
            ),
            GuiaParrafo(
              'Un elemento es cualquier cosa que quieras tener controlada. '
              'Su ficha guarda marca, modelo, fecha de instalación, coste, '
              'garantía, mantenimiento, fotos, documentos y su historial.',
            ),
            GuiaParrafo(
              'Un elemento que ya no usas se puede archivar: deja de verse en '
              'la lista pero conserva su historial.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.history,
          titulo: 'Eventos y trabajos',
          bloques: [
            GuiaParrafo(
              'Un evento es cualquier cosa que le pasa a un elemento: una '
              'avería, una reparación, una revisión, una compra o una nota. '
              'Queda en su historial con la fecha, el tipo y lo que costó.',
            ),
            GuiaParrafo(
              'Un trabajo es un evento con un profesional: lleva presupuesto, '
              'pagos, citas y documentos.',
            ),
            GuiaApartado(
              titulo: 'Añadir un evento',
              texto:
                  'En la ficha del elemento, «Añadir evento»: escanear una '
                  'factura, añadirlo a mano o con el código de un '
                  'profesional (el trabajo se guarda en ese elemento).',
            ),
            GuiaNota(
              'La fecha de un evento es cuando ocurrió o se hizo, no la de '
              'la garantía (esa va aparte).',
            ),
            GuiaParrafo(
              'Si lo hace un profesional de Repara Pro, marca «¿Lo hace un '
              'profesional de Repara Pro?». Al guardar, se abre la ficha y '
              'desde ahí lo invitas.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.handyman_outlined,
          titulo: 'Un trabajo con profesional',
          bloques: [
            GuiaParrafo(
              'La ficha del trabajo es la misma que ve tu profesional en '
              'Repara Pro.',
            ),
            GuiaApartado(
              titulo: 'Arriba',
              texto:
                  'La foto de portada, el título, el estado (se pone solo '
                  'según lo que pasa: por ejemplo, con el presupuesto '
                  'aceptado pasa a «En curso»), la fecha y una referencia '
                  'corta del trabajo, tipo T-7K3F.',
            ),
            GuiaApartado(
              titulo: 'Presupuesto, Pagado y Pendiente',
              texto:
                  'Lo acordado (presupuesto más cambios aceptados), lo que '
                  'llevas pagado y lo que falta, con una barra de progreso.',
            ),
            GuiaApartado(
              titulo: 'Pestañas',
              texto:
                  'Actividad (lo último que ha pasado, presupuestos y '
                  'cambios), Citas, Pagos y Documentos.',
            ),
            GuiaApartado(
              titulo: 'Quién hace qué',
              texto:
                  'Tu profesional envía el presupuesto, los cambios de '
                  'presupuesto, las citas y los documentos del trabajo. Tú '
                  'aceptas o rechazas presupuestos y cambios, confirmas o '
                  'rechazas citas (o propones otra fecha) y apuntas los '
                  'pagos. Los dos podéis añadir fotos.',
            ),
            GuiaApartado(
              titulo: '«Añadir pago, documento o foto»',
              texto:
                  'El botón de abajo. Un pago, con o sin justificante, cuenta '
                  'en Pagado y Pendiente. «Otro documento mío» es para lo '
                  'que pagaste tú (la garantía de algo que compraste, la '
                  'factura del material): se archiva y no cambia importes.',
            ),
            GuiaApartado(
              titulo: 'Al terminar',
              texto:
                  'Cuando el profesional marca que ha terminado, te pide que '
                  'lo confirmes. Puedes confirmarlo o decir «Todavía no». '
                  'Después puedes valorar el trabajo.',
            ),
            GuiaNota(
              'Si guardas una factura mayor que el presupuesto, la app te '
              'pregunta si es de otro gasto. Guardarla no cambia lo que '
              'debes.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.photo_library_outlined,
          titulo: 'Fotos y portada del trabajo',
          bloques: [
            GuiaParrafo(
              'Añade fotos a cualquier evento. En un trabajo con '
              'profesional, él también sube las fotos de cómo quedó al '
              'terminar.',
            ),
            GuiaParrafo(
              'Con el icono de la cámara de la cabecera eliges la portada: '
              'una foto de «Antes» y otra de «Después», entre las tuyas y '
              'las del profesional. También puedes hacer una foto en ese '
              'momento. Si eliges dos, en la ficha se pasa de una a otra '
              'deslizando.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.description_outlined,
          titulo: 'Documentos',
          bloques: [
            GuiaParrafo(
              'Escanea facturas, garantías, manuales o contratos. La IA lee '
              'los datos (importe, fecha, proveedor…) y te los propone. Tú '
              'los revisas antes de guardar.',
            ),
            GuiaParrafo(
              'En un trabajo con profesional, cada documento dice de quién '
              'es: «Del profesional», «Subido por ti» o «Subido en casa». '
              'Lo del profesional no se puede editar ni borrar desde aquí.',
            ),
            GuiaParrafo(
              'Todos los documentos de la casa están en Ajustes → Tu '
              'vivienda → Documentos.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.verified_user_outlined,
          titulo: 'Garantías',
          bloques: [
            GuiaParrafo(
              'Al guardar un documento de garantía, pon su fecha en «Válida '
              'hasta». La IA la propone si la encuentra en el documento.',
            ),
            GuiaParrafo(
              'El trabajo enseña «Garantía hasta…», la del profesional o la '
              'del documento, la que llegue más lejos.',
            ),
            GuiaParrafo(
              'Si es posterior a la que tenía el elemento, la app te '
              'pregunta si quieres actualizarla. Solo cambia si dices que '
              'sí.',
            ),
            GuiaParrafo(
              'La ficha del elemento enseña la garantía vigente, de qué '
              'trabajo viene y las anteriores.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.build_circle_outlined,
          titulo: 'Revisiones y mantenimiento',
          bloques: [
            GuiaParrafo(
              'En la ficha de un elemento puedes poner cada cuánto toca '
              'revisarlo. La IA puede proponer un intervalo; tú lo '
              'confirmas.',
            ),
            GuiaParrafo(
              'Cuando la haces, márcala como hecha. Con «Repetir '
              'mantenimiento» apuntas la nueva revisión con los datos de la '
              'anterior.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.event_outlined,
          titulo: 'Citas',
          bloques: [
            GuiaParrafo(
              'Tu profesional te propone una cita desde Repara Pro. Te llega '
              'un aviso y la ves en la tarjeta Citas de Inicio y en la '
              'pestaña Citas del trabajo.',
            ),
            GuiaParrafo(
              'Puedes confirmarla, rechazarla o proponer otra fecha. Poco '
              'antes de la hora os llega un recordatorio a los dos.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.vpn_key_outlined,
          titulo: 'Vincular un trabajo con tu profesional',
          bloques: [
            GuiaApartado(
              titulo: 'Si te manda un código',
              texto:
                  'Tu profesional crea el trabajo en Repara Pro y te manda un '
                  'código por WhatsApp. Escríbelo en Inicio → Tus accesos '
                  'rápidos → Código de un profesional, en el botón + o en '
                  '«Añadir evento» de un elemento (así se guarda ahí mismo). '
                  'Si aún no tienes cuenta, al registrarte pulsa «Tengo un '
                  'código».',
            ),
            GuiaApartado(
              titulo: 'Si lo invitas tú',
              texto:
                  'Desde la ficha del trabajo invitas a tu profesional. Si '
                  'todavía no tiene cuenta en Repara Pro, le pasas un código '
                  'para que se vincule al registrarse.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.people_outline,
          titulo: 'Contactos y profesionales cercanos',
          bloques: [
            GuiaParrafo(
              'Contactos es tu libreta de profesionales de confianza. Puedes '
              'importarlos de la agenda del móvil, llamarlos o invitarlos a '
              'un trabajo.',
            ),
            GuiaParrafo(
              '«Cercanos» te ayuda a encontrar profesionales con Repara Pro '
              'cerca de ti cuando no tienes a nadie. Nunca ves su ubicación '
              'exacta, solo una distancia aproximada.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.picture_as_pdf_outlined,
          titulo: 'Expediente de la vivienda',
          bloques: [
            GuiaParrafo(
              'Junta en un PDF todo el historial de tu casa: elementos, '
              'trabajos, importes, garantías y documentos. Útil para vender, '
              'asegurar o pedir financiación.',
            ),
            GuiaParrafo(
              'Está en Inicio → Tus accesos rápidos y en Ajustes → Tu '
              'vivienda. '
              'También puedes sacar el PDF de un solo elemento o de un '
              'trabajo.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.notifications_outlined,
          titulo: 'Avisos',
          bloques: [
            GuiaParrafo(
              'Te avisamos de presupuestos, cambios, citas, pagos y del '
              'final de los trabajos. Están en la campana y, si lo '
              'permites, como notificación en el móvil.',
            ),
            GuiaParrafo(
              'En Ajustes → Notificaciones eliges qué tipos de aviso '
              'quieres recibir.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.home_work_outlined,
          titulo: 'Tu vivienda y varias viviendas',
          bloques: [
            GuiaParrafo(
              'En Ajustes → Tu vivienda cambias el nombre, ves los miembros '
              'y tienes el código para invitar a alguien de casa. Todos los '
              'miembros ven y editan lo mismo.',
            ),
            GuiaParrafo(
              'Desde ahí también creas otra vivienda o te unes a otra con su '
              'código. Para cambiar de una a otra, toca tu vivienda arriba '
              'en Inicio.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.shield_outlined,
          titulo: 'Seguridad y privacidad',
          bloques: [
            GuiaPunto(
              'Puedes proteger tus documentos con Face ID o huella, desde '
              'Ajustes.',
            ),
            GuiaPunto(
              'Tu profesional solo ve el trabajo al que le invitas, nunca el '
              'resto de tu casa.',
            ),
            GuiaPunto(
              'Las valoraciones solo se hacen sobre trabajos reales hechos '
              'dentro de Repara.',
            ),
            GuiaPunto(
              'En Ajustes puedes cambiar el tema (claro, oscuro o como el '
              'móvil) y eliminar tu cuenta: antes se explica qué se borra.',
            ),
          ],
        ),
      ],
      preguntas: [
        GuiaPregunta(
          pregunta: '¿Necesito que mi profesional use REPARA?',
          respuesta:
              'No. Puedes apuntar cualquier evento y quién lo hizo. Si tu '
              'profesional usa Repara Pro, todo queda conectado.',
        ),
        GuiaPregunta(
          pregunta: '¿Qué diferencia hay entre un elemento, un evento y un '
              'trabajo?',
          respuesta:
              'El elemento es la cosa (la caldera). El evento es algo que le '
              'pasa (la revisión anual). Un trabajo es un evento con un '
              'profesional, con presupuesto y pagos.',
        ),
        GuiaPregunta(
          pregunta: '¿Por qué no puedo subir el presupuesto en un trabajo con '
              'profesional?',
          respuesta:
              'Porque el presupuesto y los cambios los envía tu profesional '
              'y tú los aceptas. Si el profesional no usa la app, el trabajo '
              'es tuyo y puedes subirlo todo.',
        ),
        GuiaPregunta(
          pregunta: 'Me ha llegado un código por WhatsApp, ¿dónde lo pongo?',
          respuesta:
              'En Inicio → Tus accesos rápidos → Código de un profesional. '
              'También en el botón + o en «Añadir evento» de un elemento.',
        ),
        GuiaPregunta(
          pregunta: '¿Puedo tener más de una vivienda?',
          respuesta:
              'Sí. En Ajustes → Tu vivienda creas otra o te unes a una con su '
              'código. Cambias de una a otra tocando tu vivienda en Inicio.',
        ),
        GuiaPregunta(
          pregunta: 'Si elimino mi cuenta, ¿qué pasa con mi vivienda?',
          respuesta:
              'Si eres el único miembro, se borra también la vivienda con su '
              'historial, documentos y fotos. Si la compartes, solo sales '
              'tú.',
        ),
      ],
    );
  }
}
