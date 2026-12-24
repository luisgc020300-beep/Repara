// apps/repara_pro/lib/screens/guia_uso_pro_screen.dart
//
// Guía de uso de REPARA Pro, al día con todo lo que hace la app (CEO,
// 2026-12-23). Mismo estilo que la de Hogar (repara_ui/guia_uso_widgets.dart):
// apartados plegables con frases cortas y preguntas frecuentes. Solo
// describe lo que existe; nada de lo que aún no está hecho.
import 'package:flutter/material.dart';
import 'package:repara_ui/guia_uso_widgets.dart';

class GuiaUsoProScreen extends StatelessWidget {
  const GuiaUsoProScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const GuiaUsoVista(
      titulo: 'Todo lo que hace REPARA Pro',
      intro:
          'Tus trabajos, presupuestos, citas y cobros en un solo sitio, '
          'conectados con la app de tus clientes. Aquí tienes cada parte, '
          'explicada en pocas palabras.',
      secciones: [
        GuiaSeccion(
          icono: Icons.info_outline,
          titulo: 'Qué es REPARA Pro',
          abierta: true,
          bloques: [
            GuiaParrafo(
              'REPARA Pro es la app hermana de REPARA Hogar, para '
              'fontaneros, electricistas y demás profesionales.',
            ),
            GuiaParrafo(
              'Con un cliente que usa REPARA Hogar, le mandas el '
              'presupuesto, los cambios, las citas y los documentos, y él lo '
              've todo en su app. Con un cliente que no la usa, llevas igual '
              'de ordenado tu trabajo como trabajo privado.',
            ),
            GuiaParrafo(
              'Abajo tienes cuatro pestañas: Inicio, Trabajos, Clientes y '
              'Económico.',
            ),
            GuiaNota(
              'La primera vez que entras con una cuenta nueva hay que '
              'activar el perfil profesional. Es un paso único.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.dashboard_outlined,
          titulo: 'Inicio',
          bloques: [
            GuiaApartado(
              titulo: 'Trabajos activos',
              texto:
                  'Lo presupuestado, lo cobrado y lo pendiente de tus '
                  'trabajos abiertos y de los terminados que aún te deben. '
                  'Toca «cobrado» o «pendiente» para ir a Pagos; lo de otros '
                  'meses está en Económico.',
            ),
            GuiaApartado(
              titulo: 'El menú',
              texto:
                  'Presupuestos, Citas, Pagos y Documentos: cada uno abre su '
                  'pantalla y te dice de un vistazo cómo va (citas de hoy, '
                  'lo pendiente de cobro, presupuestos esperando y '
                  'documentos).',
            ),
            GuiaApartado(
              titulo: 'Invitaciones y avisos',
              texto:
                  'Las invitaciones de clientes que tienes que aceptar, el '
                  'botón «¿Un cliente te ha dado un código?», lo que necesita '
                  'tu atención (cada trabajo con lo que le falta: poner '
                  'fecha, una cita sin confirmar, un cambio sin respuesta, '
                  'lo que te deben…; al tocarlo vas a donde se resuelve) y '
                  'la actividad reciente. La campana abre tus avisos.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.build_outlined,
          titulo: 'Trabajos',
          bloques: [
            GuiaParrafo(
              'Todos tus trabajos en una lista: los compartidos con un '
              'cliente de REPARA Hogar y los privados.',
            ),
            GuiaApartado(
              titulo: 'Activos, Cobro pendiente y Finalizados',
              texto:
                  'El selector de arriba filtra la lista. «Cobro pendiente» '
                  'enseña todo trabajo con dinero por cobrar, esté en curso o '
                  'terminado; el mismo cálculo que Pagos → Pendiente.',
            ),
            GuiaApartado(
              titulo: 'Tablero',
              texto:
                  'Con el icono de arriba ves los trabajos por fase (sin '
                  'presupuestar, presupuesto enviado, en curso, terminado…). '
                  'Elige la fase con el botón «Fase»; incluye también los '
                  'privados.',
            ),
            GuiaParrafo('Con el botón + creas un trabajo privado nuevo.'),
          ],
        ),
        GuiaSeccion(
          icono: Icons.people_outline,
          titulo: 'Clientes compartidos y clientes privados',
          bloques: [
            GuiaParrafo(
              'Un cliente compartido nace cuando aceptas una invitación de '
              'REPARA Hogar. Por privacidad, no ves su teléfono ni su correo: '
              'el contacto sigue siendo el que ya teníais.',
            ),
            GuiaParrafo(
              'Un cliente privado lo creas tú con el botón + de Clientes, '
              'para alguien que aún no usa REPARA Hogar. Aquí sí guardas sus '
              'datos de contacto.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.link,
          titulo: 'Vincular un trabajo con REPARA Hogar',
          bloques: [
            GuiaParrafo(
              'Desde un trabajo privado, «Vincular con REPARA Hogar» te da '
              'dos caminos:',
            ),
            GuiaPunto(
              'Por correo: si tu cliente ya usa Repara, le llega la '
              'invitación directamente.',
            ),
            GuiaPunto(
              'Por código: compártelo por WhatsApp. Si no tiene cuenta, al '
              'registrarse pulsa «Tengo un código». Si ya la tiene, lo mete '
              'en Inicio → Tus accesos rápidos → Código de un profesional.',
            ),
            GuiaParrafo(
              'Cuando el cliente acepta, el trabajo pasa a ser compartido y '
              'ya puedes mandarle el presupuesto.',
            ),
            GuiaNota(
              'Si es un cliente el que te invita a ti y te da un código, '
              'mételo en Inicio → «¿Un cliente te ha dado un código?» o en '
              'Ajustes.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.description_outlined,
          titulo: 'La ficha del trabajo',
          bloques: [
            GuiaParrafo(
              'Es la misma ficha que ve tu cliente en REPARA Hogar.',
            ),
            GuiaApartado(
              titulo: 'Arriba',
              texto:
                  'El elemento y el tipo, el título, el estado (se pone solo '
                  'según lo que pasa: con el presupuesto aceptado pasa a «En '
                  'curso»), la fecha y la referencia corta del trabajo, tipo '
                  'T-7K3F.',
            ),
            GuiaApartado(
              titulo: 'Presupuesto, Pagado y Pendiente',
              texto:
                  'Lo acordado, lo que ha apuntado tu cliente como pagado y lo '
                  'que falta, con una barra de progreso.',
            ),
            GuiaApartado(
              titulo: 'Pestañas',
              texto:
                  'Actividad (lo último, presupuestos, cambios, garantía, '
                  'compartir y PDF), Citas, Pagos y Documentos.',
            ),
            GuiaApartado(
              titulo: '«Añadir presupuesto, cita o foto»',
              texto:
                  'El botón de abajo abre «¿Qué quieres añadir?»: un '
                  'presupuesto (o un cambio de presupuesto si ya hay uno '
                  'aceptado), una cita, fotos o un documento. Tu cliente '
                  'tiene que aceptar presupuestos y cambios, y puede '
                  'confirmar las citas.',
            ),
            GuiaParrafo(
              'Solo ves este trabajo, nunca el resto de la casa de tu '
              'cliente.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.request_quote_outlined,
          titulo: 'Presupuestos, cambios y pagos',
          bloques: [
            GuiaParrafo(
              'Envías un presupuesto y tu cliente lo acepta o lo rechaza. Si '
              'lo rechaza, puedes mandar una nueva versión.',
            ),
            GuiaParrafo(
              'Si durante el trabajo hace falta algo que no estaba previsto, '
              'propones un cambio de presupuesto. También lo tiene que '
              'aceptar.',
            ),
            GuiaParrafo(
              'Lo acordado es el presupuesto aceptado más los cambios '
              'aceptados. Los pagos los apunta tu cliente desde REPARA Hogar; '
              'tú los ves, pero no los marcas.',
            ),
            GuiaParrafo(
              'Si ya tienes el presupuesto en PDF o en papel, súbelo como '
              'documento: la app te ofrece enviarlo como presupuesto formal.',
            ),
            GuiaApartado(
              titulo: 'La pantalla Presupuestos',
              texto:
                  'Desde Inicio: todos tus presupuestos con filtros de estado, '
                  'cliente y trabajo. «Nuevo presupuesto» empieza eligiendo el '
                  'trabajo (o creando uno), y «Cambiar / ampliar» sale en los '
                  'aceptados.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.calendar_month_outlined,
          titulo: 'Citas',
          bloques: [
            GuiaParrafo(
              'Desde Inicio → Citas ves el mes entero. Los días con citas '
              'salen rellenos y con el número de citas. Desliza para cambiar '
              'de mes.',
            ),
            GuiaParrafo(
              '«Por trabajos» enseña la próxima cita de cada trabajo activo, '
              'y el botón «Trabajo» filtra el calendario.',
            ),
            GuiaParrafo(
              'Toca la cita de un trabajo para abrir su ficha; el lápiz '
              'edita la cita. Si marcas «Compartir con el cliente», la ve en '
              'su app, puede confirmarla y os llega un recordatorio poco '
              'antes.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.euro_outlined,
          titulo: 'Pagos',
          bloques: [
            GuiaParrafo(
              'Desde Inicio → Pagos. «Cobrado» lista cada pago con su total '
              'arriba; «Pendiente», los trabajos con dinero por cobrar.',
            ),
            GuiaParrafo(
              'Filtra por cliente, trabajo (por referencia o título) y '
              'periodo: este mes, un mes o un trimestre. En «Filtros '
              'avanzados» tienes importe, fechas y método de pago.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.folder_outlined,
          titulo: 'Documentos',
          bloques: [
            GuiaParrafo(
              'Desde Inicio → Documentos: los de todos tus trabajos, con '
              'buscador, filtros de tipo, cliente, trabajo y periodo, y '
              '«Ver todos» para quitarlos.',
            ),
            GuiaParrafo(
              'Cada documento dice si lo subiste tú o tu cliente.',
            ),
            GuiaNota(
              'Si subes una factura mayor que lo acordado, la app te '
              'pregunta si es de otro gasto. Guardarla no cambia lo que te '
              'deben.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.task_alt,
          titulo: 'Finalizar un trabajo',
          bloques: [
            GuiaParrafo(
              '«Finalizar trabajo» está en la pestaña Actividad y en el menú '
              '⋮ de la ficha. Si falta por cobrar, te avisa antes.',
            ),
            GuiaParrafo(
              'Al finalizar indicas los meses de garantía, la próxima '
              'revisión y fotos de cómo quedó. Tu cliente lo confirma desde '
              'su app.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.pie_chart_outline,
          titulo: 'Económico',
          bloques: [
            GuiaParrafo(
              'Totales y gráficas: importe acordado, cobrado en el periodo '
              'que elijas, pendiente de cobro, desglose, evolución de cobros '
              'y trabajos por estado.',
            ),
            GuiaParrafo(
              'No sustituye a un programa de contabilidad: es tu visión de '
              'conjunto. Las tarjetas de cobrado y pendiente llevan a '
              'Pagos.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.star_outline,
          titulo: 'Reputación y Cercanos',
          bloques: [
            GuiaParrafo(
              'En Ajustes → Mi reputación ves tu nota media y los '
              'comentarios. Solo valoran clientes con trabajos reales hechos '
              'en Repara.',
            ),
            GuiaParrafo(
              'Si activas «Visible cerca de ti», los propietarios que buscan '
              'un profesional cerca pueden encontrarte. Nunca ven tu '
              'ubicación exacta.',
            ),
          ],
        ),
        GuiaSeccion(
          icono: Icons.shield_outlined,
          titulo: 'Seguridad y ajustes',
          bloques: [
            GuiaPunto(
              'Puedes proteger los documentos con Face ID o huella, desde '
              'Ajustes.',
            ),
            GuiaPunto(
              'Nunca ves el teléfono ni el correo de un cliente de REPARA '
              'Hogar, solo su nombre y el trabajo.',
            ),
            GuiaPunto(
              'En Ajustes editas tu perfil profesional, eliges qué avisos '
              'recibir, el tema (claro, oscuro o como el móvil) e invitas a '
              'un cliente a Repara.',
            ),
          ],
        ),
      ],
      preguntas: [
        GuiaPregunta(
          pregunta: '¿Mis clientes tienen que usar REPARA Hogar?',
          respuesta:
              'No. Con los clientes privados llevas igual tu trabajo. Si '
              'usan REPARA Hogar, todo queda conectado.',
        ),
        GuiaPregunta(
          pregunta: '¿Un cambio de presupuesto aceptado es un cobro?',
          respuesta:
              'No. Suma a lo acordado, pero solo cuenta como cobrado cuando '
              'tu cliente apunta el pago.',
        ),
        GuiaPregunta(
          pregunta: '¿Por qué no puedo marcar un pago como recibido?',
          respuesta:
              'Hoy los pagos los apunta tu cliente desde REPARA Hogar. Por '
              'eso en Pagos dice «Apuntado por el cliente».',
        ),
        GuiaPregunta(
          pregunta: '¿Qué es la referencia T-7K3F?',
          respuesta:
              'Un identificador corto del trabajo, el mismo para ti y para '
              'tu cliente. Sirve para buscarlo en Pagos, Presupuestos y '
              'Documentos.',
        ),
      ],
    );
  }
}
