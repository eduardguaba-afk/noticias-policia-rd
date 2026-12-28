import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'datos.dart';
import 'resumen.dart';

Future<void> main() async {
  await initializeDateFormatting('es');
  Intl.defaultLocale = 'es';
  runApp(const App());
}

ThemeData _tema(Brightness b) {
  final claro = b == Brightness.light;
  final c = ColorScheme.fromSeed(seedColor: const Color(0xFF1F4E79), brightness: b).copyWith(
    primary: claro ? const Color(0xFF1F4E79) : const Color(0xFF8FBCE6),
    surface: claro ? const Color(0xFFF7F8FA) : const Color(0xFF12161B),
    surfaceContainer: claro ? Colors.white : const Color(0xFF1B2128),
    onSurface: claro ? const Color(0xFF18202A) : const Color(0xFFE6EAEF),
    onSurfaceVariant: claro ? const Color(0xFF55606E) : const Color(0xFFA3AEBB),
    outlineVariant: claro ? const Color(0xFFDDE2E8) : const Color(0xFF2E3640),
  );
  return ThemeData(colorScheme: c, scaffoldBackgroundColor: c.surface);
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Monitor de noticias policiales RD',
        debugShowCheckedModeBanner: false,
        theme: _tema(Brightness.light),
        darkTheme: _tema(Brightness.dark),
        home: const Inicio(),
      );
}

class Inicio extends StatefulWidget {
  const Inicio({super.key, this.cargador = cargar});
  final Future<Datos> Function() cargador;
  @override
  State<Inicio> createState() => _InicioState();
}

class _InicioState extends State<Inicio> {
  late Future<Datos> _datos = widget.cargador();
  final _texto = TextEditingController();
  int _vista = 0; // 0 todas, 1 director, 2 resumen
  String? _tema, _medio;
  int? _dias;

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  void _recargar() => setState(() => _datos = widget.cargador());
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
              if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
              if (s.hasError) {
                return _Aviso('No se pudieron cargar las noticias. Revisa tu conexión.', 'Reintentar', _recargar);
              }
              return _contenido(s.data!);
            },
          ),
        ),
      );

  Widget _contenido(Datos d) {
    final lista = filtrar(d.noticias,
        texto: _texto.text, tema: _tema, medio: _medio, dias: _dias, soloDirector: _vista == 1);
    final filas = <Object>[];
    DateTime? dia;
    for (final n in lista) {
      if (n.dia != dia) filas.add(dia = n.dia);
      filas.add(n);
    }
    return SelectionArea(
      child: CustomScrollView(slivers: [
        _franja(_cabecera(d)),
        if (_vista == 2)
          _franja(Resumen(
              datos: d,
              alElegirTema: (t) => setState(() {
                    _limpiar();
                    _tema = t;
                    _vista = 0;
                  })))
        else ...[
          _franja(_filtros(d, lista.length)),
          if (lista.isEmpty)
            _franja(SizedBox(
                height: 220, child: _Aviso('Ninguna noticia coincide con estos filtros.', 'Quitar filtros', _limpiar)))
          else
            SliverList.builder(
              itemCount: filas.length,
              itemBuilder: (_, i) => _centrado(switch (filas[i]) {
                DateTime f => _Dia(f),
                Noticia n => _Fila(n, marcarDirector: _vista == 0),
                _ => const SizedBox(),
              }),
            ),
        ],
        _franja(Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Text(
            'Sitio independiente, no oficial. Los titulares pertenecen a cada medio y enlazan a la nota original. '
            'Los temas se asignan automáticamente y pueden tener errores. Una noticia sobre un arresto o una denuncia '
            'no prueba culpabilidad.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        )),
      ]),
    );
  }

  Widget _centrado(Widget w) => Center(
      child: Container(
          constraints: const BoxConstraints(maxWidth: 860),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          width: double.infinity,
          child: w));
  Widget _franja(Widget w) => SliverToBoxAdapter(child: _centrado(w));

  Widget _cabecera(Datos d) {
    final t = Theme.of(context), gris = t.colorScheme.onSurfaceVariant;
    final dias = hoyRD().difference(d.director.desde).inDays;
    final suyas = d.noticias.where((n) => n.sobreDirector).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 24),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
            child: Text('Noticias de la Policía Nacional',
                style: t.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.15))),
        IconButton(onPressed: _recargar, icon: const Icon(Icons.refresh), tooltip: 'Volver a cargar'),
      ]),
      const SizedBox(height: 4),
      Text('República Dominicana. Actualizado el ${DateFormat("d 'de' MMMM, h:mm a").format(d.actualizado)}',
          style: t.textTheme.bodyMedium?.copyWith(color: gris)),
      const SizedBox(height: 20),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
            color: t.colorScheme.surfaceContainer,
            border: Border.all(color: t.colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(10)),
        child: Wrap(spacing: 40, runSpacing: 16, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Director general actual', style: t.textTheme.bodySmall?.copyWith(color: gris)),
            Text(d.director.nombre, style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
            Text('${d.director.rango}. Decreto ${d.director.decreto}, ${DateFormat("d 'de' MMMM 'de' y").format(d.director.desde)}',
                style: t.textTheme.bodyMedium?.copyWith(color: gris)),
          ]),
          _dato('$dias', 'días en el cargo'),
          _dato(NumberFormat.decimalPattern('en').format(suyas), 'noticias sobre su gestión'),
          _dato(NumberFormat.decimalPattern('en').format(d.noticias.length), 'noticias en total'),
        ]),
      ),
      const SizedBox(height: 20),
      SegmentedButton<int>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: 0, label: Text('Todas')),
          ButtonSegment(value: 1, label: Text('Director')),
          ButtonSegment(value: 2, label: Text('Resumen')),
        ],
        selected: {_vista},
        onSelectionChanged: (s) => setState(() => _vista = s.first),
      ),
      const SizedBox(height: 16),
    ]);
  }

  Widget _dato(String n, String que) {
    final t = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(n, style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, color: t.colorScheme.primary)),
      Text(que, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
    ]);
  }

  Widget _filtros(Datos d, int total) {
    final t = Theme.of(context);
    List<String> valores(String Function(Noticia) f) {
      final c = conteo(d.noticias.map(f));
      return c.keys.toList();
    }

    final activos = _texto.text.isNotEmpty || _tema != null || _medio != null || _dias != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextField(
        controller: _texto,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
            hintText: 'Buscar en los titulares', prefixIcon: Icon(Icons.search), border: OutlineInputBorder(), isDense: true),
      ),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        _menu<int>('Cualquier fecha', _dias, const {1: 'Hoy', 7: 'Últimos 7 días', 30: 'Últimos 30 días', 90: 'Últimos 90 días'},
            (v) => _dias = v),
        _menu<String>('Todos los temas', _tema, {for (final x in valores((n) => n.tema)) x: x}, (v) => _tema = v),
        _menu<String>('Todos los medios', _medio, {for (final x in valores((n) => n.medio)) x: x}, (v) => _medio = v),
        if (activos) TextButton(onPressed: _limpiar, child: const Text('Quitar filtros')),
      ]),
      const SizedBox(height: 12),
      Text(total == 1 ? '1 noticia' : '${NumberFormat.decimalPattern('en').format(total)} noticias',
          style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
    ]);
  }

  Widget _menu<T>(String todos, T? valor, Map<T, String> opciones, void Function(T?) poner) {
    final c = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      width: MediaQuery.sizeOf(context).width < 560 ? 158 : 205,
      decoration: BoxDecoration(
          color: c.surfaceContainer,
          border: Border.all(color: valor == null ? c.outlineVariant : c.primary),
          borderRadius: BorderRadius.circular(8)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T?>(
          value: valor,
          isExpanded: true,
          style: Theme.of(context).textTheme.bodyMedium,
          menuMaxHeight: 420,
          items: [
            DropdownMenuItem<T?>(value: null, child: Text(todos, overflow: TextOverflow.ellipsis)),
            for (final e in opciones.entries) DropdownMenuItem<T?>(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() => poner(v)),
        ),
      ),
    );
  }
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
      child: Text(hace == 0 ? 'Hoy' : hace == 1 ? 'Ayer' : f[0].toUpperCase() + f.substring(1),
          style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
    );
  }
}

class _Fila extends StatelessWidget {
  const _Fila(this.n, {required this.marcarDirector});
  final Noticia n;
  final bool marcarDirector;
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
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.outlineVariant))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(n.titulo, style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500, height: 1.3)),
            if (n.resumen.isNotEmpty)
              Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(n.resumen,
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.bodyMedium?.copyWith(color: c.onSurfaceVariant))),
            const SizedBox(height: 6),
            Wrap(spacing: 14, children: [
              Text(n.medio, style: t.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
              Text(DateFormat('h:mm a').format(n.publicada), style: t.textTheme.bodySmall?.copyWith(color: c.onSurfaceVariant)),
              Text(n.tema, style: t.textTheme.bodySmall?.copyWith(color: c.onSurfaceVariant)),
              if (marcarDirector && n.sobreDirector)
                Text('Director', style: t.textTheme.bodySmall?.copyWith(color: c.primary, fontWeight: FontWeight.w700)),
            ]),
          ]),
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
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(texto, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        FilledButton(onPressed: accion, child: Text(boton)),
      ]));
}
