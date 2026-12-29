import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import 'datos.dart';
import 'hechos.dart';
import 'resumen.dart';

const departamento = 'Departamento de Litigación y Defensoría Policial';

Future<void> main() async {
  await initializeDateFormatting('es');
  Intl.defaultLocale = 'es';
  runApp(const App());
}

// Colores de la página oficial de la Policía Nacional y de la franja de sus uniformes y patrullas.
const azul = Color(0xFF003670), dorado = Color(0xFFFFCC00), celeste = Color(0xFF4DB3F0);

ThemeData _tema() {
  final c = ColorScheme.fromSeed(seedColor: azul).copyWith(
    primary: azul,
    secondaryContainer: azul,
    onSecondaryContainer: Colors.white,
    surface: Colors.white,
    surfaceContainer: const Color(0xFFF5F7FA),
    onSurface: const Color(0xFF18202A),
    onSurfaceVariant: const Color(0xFF55606E),
    outlineVariant: const Color(0xFFDDE2E8),
  );
  return ThemeData(colorScheme: c, scaffoldBackgroundColor: c.surface);
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Monitor de noticias policiales RD',
    debugShowCheckedModeBanner: false,
    theme: _tema(),
    home: const Inicio(),
  );
}

enum _Vista { importantes, todas, director, resumen }

class Inicio extends StatefulWidget {
  const Inicio({super.key, this.cargador = cargar});
  final Future<Datos> Function() cargador;
  @override
  State<Inicio> createState() => _InicioState();
}

class _InicioState extends State<Inicio> with WidgetsBindingObserver {
  late Future<Datos> _datos = widget.cargador();
  final _texto = TextEditingController();
  _Vista _vista = _Vista.importantes;
  String? _tema, _medio;
  int? _dias;

  Timer? _reloj;
  DateTime _ultima = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reloj = Timer.periodic(const Duration(minutes: 5), (_) => _renovar());
    _abrirVersionNueva();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    // Al volver a la app después de un rato, traer lo último.
    if (estado == AppLifecycleState.resumed && DateTime.now().difference(_ultima).inMinutes >= 2) _renovar();
  }

  Future<void> _abrirVersionNueva() async {
    try {
      final nueva = await buscarVersionNueva();
      if (nueva != null && mounted) await launchUrl(nueva, webOnlyWindowName: '_self');
    } catch (_) {
      // Sin conexión: se intenta de nuevo en la próxima renovación.
    }
  }

  /// Trae noticias nuevas sin borrar la pantalla ni los filtros.
  Future<void> _renovar() async {
    _ultima = DateTime.now();
    try {
      final d = await widget.cargador();
      if (mounted) {
        setState(() {
          _datos = SynchronousFuture(d);
        });
      }
    } catch (_) {
      return; // se conservan las noticias que ya estaban
    }
    if (_texto.text.isEmpty) await _abrirVersionNueva();
  }

  @override
  void dispose() {
    _reloj?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _texto.dispose();
    super.dispose();
  }

  void _recargar() {
    setState(() {
      _datos = widget.cargador();
    });
    _abrirVersionNueva();
  }

  void _limpiar() => setState(() {
    _texto.clear();
    _tema = _medio = null;
    _dias = null;
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: FutureBuilder<Datos>(
        future: _datos,
        builder: (context, s) {
          if (s.connectionState != ConnectionState.done && !s.hasData) return const Center(child: CircularProgressIndicator());
          if (s.hasError) {
            return _Aviso('No se pudieron cargar las noticias. Revisa tu conexión.', 'Reintentar', _recargar);
          }
          return _contenido(s.data!);
        },
      ),
    ),
  );

  Widget _contenido(Datos d) {
    final importantes = _vista == _Vista.importantes;
    final lista = filtrar(
      d.noticias,
      texto: _texto.text,
      tema: _tema,
      medio: _medio,
      dias: _dias ?? (importantes ? 7 : null),
      soloDirector: _vista == _Vista.director,
    );
    var hechos = visibles(d.hechos, lista.toSet());
    if (importantes) {
      hechos = porImportancia(hechos);
      // El período elige los hechos, pero no recorta sus notas: así se ve toda la cobertura.
      if (_medio == null && _texto.text.trim().isEmpty) hechos = [for (final (h, _) in hechos) (h, h.notas)];
    } else {
      hechos.sort((a, b) => b.$2.first.publicada.compareTo(a.$2.first.publicada));
    }
    final filas = <Object>[];
    DateTime? dia;
    for (final h in hechos) {
      final suDia = h.$2.first.dia;
      if (!importantes && suDia != dia) filas.add(dia = suDia);
      filas.add(h);
    }
    final cuantos = NumberFormat.decimalPattern('en');
    final total = importantes
        ? (hechos.length == 1
              ? '1 hecho importante'
              : '${cuantos.format(hechos.length)} hechos importantes, de mayor a menor peso')
        : '${cuantos.format(lista.length)} ${lista.length == 1 ? 'noticia' : 'noticias'}'
              '${hechos.length < lista.length ? ' sobre ${cuantos.format(hechos.length)} hechos' : ''}';
    return SelectionArea(
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _encabezado(d)),
          _franja(_pestanas()),
          if (_vista == _Vista.resumen)
            _franja(
              Resumen(
                datos: d,
                alElegirTema: (t) => setState(() {
                  _limpiar();
                  _tema = t;
                  _vista = _Vista.todas;
                }),
              ),
            )
          else ...[
            _franja(_filtros(d, total)),
            if (hechos.isEmpty)
              _franja(
                SizedBox(height: 220, child: _Aviso('Ninguna noticia coincide con estos filtros.', 'Quitar filtros', _limpiar)),
              )
            else
              SliverList.builder(
                itemCount: filas.length,
                itemBuilder: (_, i) => _centrado(switch (filas[i]) {
                  DateTime f => _Dia(f),
                  (Hecho h, List<Noticia> v) => _FilaHecho(
                    h,
                    v,
                    key: ValueKey(v.first.url),
                    marcarDirector: _vista != _Vista.director,
                    conFecha: importantes,
                  ),
                  _ => const SizedBox(),
                }),
              ),
          ],
          _franja(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Text(
                'Recopilación automática de prensa; no es un comunicado oficial de la Policía Nacional. Los titulares y las fotos '
                'pertenecen a cada medio y enlazan a la nota original. '
                'Los temas, los grupos y la importancia se calculan automáticamente y pueden tener errores. Una noticia sobre un arresto o una denuncia '
                'no prueba culpabilidad.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _centrado(Widget w) => Center(
    child: Container(
      constraints: const BoxConstraints(maxWidth: 860),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      width: double.infinity,
      child: w,
    ),
  );
  Widget _franja(Widget w) => SliverToBoxAdapter(child: _centrado(w));

  Widget _encabezado(Datos d) {
    final t = Theme.of(context).textTheme;
    const claro = Color(0xFFC9D9EA);
    final ancho = MediaQuery.sizeOf(context).width >= 800;
    final n = NumberFormat.decimalPattern('en');
    final director = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Director general actual', style: t.bodySmall?.copyWith(color: claro)),
        const SizedBox(height: 2),
        Text(
          d.director.nombre,
          style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600, color: Colors.white),
        ),
        const SizedBox(height: 2),
        Text(
          '${d.director.rango}. Decreto ${d.director.decreto}, ${DateFormat("d 'de' MMMM 'de' y").format(d.director.desde)}',
          style: t.bodyMedium?.copyWith(color: claro),
        ),
      ],
    );
    final datos = [
      _dato('${hoyRD().difference(d.director.desde).inDays}', 'días en el cargo'),
      _dato(n.format(d.noticias.where((n) => n.sobreDirector).length), 'sobre su gestión'),
      _dato(n.format(d.noticias.length), 'noticias en total'),
    ];
    return ColoredBox(
      color: azul,
      child: Column(
        children: [
          _centrado(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 28),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        departamento,
                        style: (ancho ? t.headlineMedium : t.headlineSmall)?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: dorado,
                          height: 1.2,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _recargar,
                      color: Colors.white,
                      icon: const Icon(Icons.refresh),
                      tooltip: 'Volver a cargar',
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Noticias de la Policía Nacional',
                  style: t.titleLarge?.copyWith(fontWeight: FontWeight.w500, color: Colors.white),
                ),
                const SizedBox(height: 4),
                Text(
                  'República Dominicana. Actualizado el ${DateFormat("d 'de' MMMM, h:mm a").format(d.actualizado)}',
                  style: t.bodyMedium?.copyWith(color: claro),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Divider(height: 1, color: Color(0xFF2F5F92)),
                ),
                if (ancho)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(child: director),
                      for (final x in datos) Padding(padding: const EdgeInsets.only(left: 32), child: x),
                    ],
                  )
                else ...[
                  director,
                  const SizedBox(height: 18),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [for (final x in datos) Expanded(child: x)],
                  ),
                ],
                const SizedBox(height: 24),
              ],
            ),
          ),
          const SizedBox(
            height: 16,
            width: double.infinity,
            child: CustomPaint(painter: _FranjaCuadros()),
          ),
        ],
      ),
    );
  }

  Widget _dato(String n, String que) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          n,
          style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700, color: Colors.white),
        ),
        Text(que, style: t.bodySmall?.copyWith(color: const Color(0xFFC9D9EA))),
      ],
    );
  }

  Widget _pestanas() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 20),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SegmentedButton<_Vista>(
        showSelectedIcon: false,
        style: MediaQuery.sizeOf(context).width < 480
            ? const ButtonStyle(
                padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 4)),
                textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
              )
            : const ButtonStyle(padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12))),
        segments: const [
          ButtonSegment(value: _Vista.importantes, label: Text('Importantes')),
          ButtonSegment(value: _Vista.todas, label: Text('Todas')),
          ButtonSegment(value: _Vista.director, label: Text('Director')),
          ButtonSegment(value: _Vista.resumen, label: Text('Resumen')),
        ],
        selected: {_vista},
        onSelectionChanged: (s) => setState(() {
          _vista = s.first;
          _dias = null; // cada vista tiene su propio período inicial
        }),
      ),
    ),
  );

  Widget _filtros(Datos d, String total) {
    final t = Theme.of(context);
    List<String> valores(String Function(Noticia) f) {
      final c = conteo(d.noticias.map(f));
      return c.keys.toList();
    }

    final activos = _texto.text.isNotEmpty || _tema != null || _medio != null || _dias != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _texto,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'Buscar en los titulares',
            prefixIcon: Icon(Icons.search),
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (_vista == _Vista.importantes)
              _menu<int>('Últimos 7 días', _dias, const {
                1: 'Hoy',
                30: 'Últimos 30 días',
                90: 'Últimos 90 días',
                36500: 'Cualquier fecha',
              }, (v) => _dias = v)
            else
              _menu<int>('Cualquier fecha', _dias, const {
                1: 'Hoy',
                7: 'Últimos 7 días',
                30: 'Últimos 30 días',
                90: 'Últimos 90 días',
              }, (v) => _dias = v),
            _menu<String>('Todos los temas', _tema, {for (final x in valores((n) => n.tema)) x: x}, (v) => _tema = v),
            _menu<String>('Todos los medios', _medio, {for (final x in valores((n) => n.medio)) x: x}, (v) => _medio = v),
            if (activos) TextButton(onPressed: _limpiar, child: const Text('Quitar filtros')),
          ],
        ),
        const SizedBox(height: 12),
        Text(total, style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
      ],
    );
  }

  Widget _menu<T>(String todos, T? valor, Map<T, String> opciones, void Function(T?) poner) {
    final c = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      width: MediaQuery.sizeOf(context).width < 560 ? 158 : 205,
      decoration: BoxDecoration(
        color: c.surfaceContainer,
        border: Border.all(color: valor == null ? c.outlineVariant : c.primary),
        borderRadius: BorderRadius.circular(8),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T?>(
          value: valor,
          isExpanded: true,
          style: Theme.of(context).textTheme.bodyMedium,
          menuMaxHeight: 420,
          items: [
            DropdownMenuItem<T?>(value: null, child: Text(todos, overflow: TextOverflow.ellipsis)),
            for (final e in opciones.entries)
              DropdownMenuItem<T?>(
                value: e.key,
                child: Text(e.value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => setState(() => poner(v)),
        ),
      ),
    );
  }
}

/// Franja a cuadros de los uniformes y patrullas de la Policía.
class _FranjaCuadros extends CustomPainter {
  const _FranjaCuadros();
  @override
  void paint(Canvas canvas, Size size) {
    final lado = size.height / 2;
    canvas.drawRect(Offset.zero & size, Paint()..color = celeste);
    final oscuro = Paint()..color = const Color(0xFF00224A);
    for (var i = 0; i * lado * 2 < size.width; i++) {
      final x = i * lado * 2;
      canvas.drawRect(Rect.fromLTWH(x, 0, lado, lado), oscuro);
      canvas.drawRect(Rect.fromLTWH(x + lado, lado, lado, lado), oscuro);
    }
  }

  @override
  bool shouldRepaint(_FranjaCuadros anterior) => false;
}

class _Dia extends StatelessWidget {
  const _Dia(this.dia);
  final DateTime dia;
  @override
  Widget build(BuildContext context) {
    final hace = hoyRD().difference(dia).inDays;
    final f = DateFormat("EEEE d 'de' MMMM").format(dia);
    return Padding(
      padding: const EdgeInsets.only(top: 28, bottom: 6),
      child: Text(
        hace == 0
            ? 'Hoy'
            : hace == 1
            ? 'Ayer'
            : f[0].toUpperCase() + f.substring(1),
        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: azul),
      ),
    );
  }
}

/// Un hecho en la lista: su nota más reciente y, si hay más, un botón para verlas.
class _FilaHecho extends StatefulWidget {
  const _FilaHecho(this.hecho, this.notas, {super.key, required this.marcarDirector, required this.conFecha});
  final Hecho hecho;
  final List<Noticia> notas;
  final bool marcarDirector, conFecha;
  @override
  State<_FilaHecho> createState() => _FilaHechoState();
}

class _FilaHechoState extends State<_FilaHecho> {
  bool _abierto = false;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), c = t.colorScheme;
    final portada = Hecho.portada(widget.notas);
    final otras = widget.notas.where((n) => n != portada).toList();
    final medios = widget.notas.map((n) => n.medio).toSet().length;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Fila(portada, marcarDirector: widget.marcarDirector, conFecha: widget.conFecha),
          if (otras.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextButton.icon(
                style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
                onPressed: () => setState(() => _abierto = !_abierto),
                icon: Icon(_abierto ? Icons.expand_less : Icons.expand_more, size: 20),
                label: Text(
                  _abierto
                      ? 'Ocultar las demás notas'
                      : '${otras.length} ${otras.length == 1 ? 'nota más' : 'notas más'}${medios > 1 ? ', $medios medios en total' : ''}',
                ),
              ),
            ),
          if (_abierto)
            Padding(
              padding: const EdgeInsets.only(left: 20, bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final n in otras)
                    Semantics(
                      link: true,
                      child: InkWell(
                        onTap: () => launchUrl(Uri.parse(n.url), webOnlyWindowName: '_blank'),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(n.titulo, style: t.textTheme.bodyMedium),
                              Text(
                                '${n.medio}, ${DateFormat("d 'de' MMMM").format(n.publicada)}',
                                style: t.textTheme.bodySmall?.copyWith(color: c.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Fila extends StatelessWidget {
  const _Fila(this.n, {required this.marcarDirector, required this.conFecha});
  final Noticia n;
  final bool marcarDirector, conFecha;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), c = t.colorScheme;
    return Semantics(
      link: true,
      child: InkWell(
        onTap: () => launchUrl(Uri.parse(n.url), webOnlyWindowName: '_blank'),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Miniatura(n),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(n.titulo, style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.3)),
                    if (n.resumen.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          n.resumen,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: t.textTheme.bodyMedium?.copyWith(color: c.onSurfaceVariant),
                        ),
                      ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 14,
                      children: [
                        Text(n.medio, style: t.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
                        Text(
                          DateFormat(conFecha ? "d 'de' MMMM" : 'h:mm a').format(n.publicada),
                          style: t.textTheme.bodySmall?.copyWith(color: c.onSurfaceVariant),
                        ),
                        Text(n.tema, style: t.textTheme.bodySmall?.copyWith(color: c.onSurfaceVariant)),
                        if (marcarDirector && n.sobreDirector)
                          Text(
                            'Director',
                            style: t.textTheme.bodySmall?.copyWith(color: c.primary, fontWeight: FontWeight.w700),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const _iconos = {
  'Muertes y uso de la fuerza': Icons.report_outlined,
  'Agentes muertos o heridos': Icons.local_hospital_outlined,
  'Corrupción y disciplina': Icons.gavel,
  'Operativos y capturas': Icons.local_police_outlined,
  'Reforma y formación': Icons.school_outlined,
  'Nombramientos': Icons.badge_outlined,
  'Seguridad ciudadana': Icons.shield_outlined,
};

/// Foto de la nota o, si el medio no la ofrece, el icono de su tema.
class _Miniatura extends StatelessWidget {
  const _Miniatura(this.n);
  final Noticia n;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final chico = MediaQuery.sizeOf(context).width < 560;
    final icono = Center(
      child: Icon(_iconos[n.tema] ?? Icons.article_outlined, size: chico ? 28 : 34, color: c.primary.withValues(alpha: 0.55)),
    );
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: chico ? 96 : 144,
          height: chico ? 76 : 96,
          color: const Color(0xFFE6EDF5),
          child: n.imagen.isEmpty
              ? icono
              // <img> del navegador: las fotos de otros sitios no permiten leerse desde Flutter.
              : Image.network(
                  n.imagen,
                  fit: BoxFit.cover,
                  webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
                  errorBuilder: (_, _, _) => icono,
                ),
        ),
      ),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso(this.texto, this.boton, this.accion);
  final String texto, boton;
  final VoidCallback accion;
  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(texto, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        FilledButton(onPressed: accion, child: Text(boton)),
      ],
    ),
  );
}
