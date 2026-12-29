import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'datos.dart';

/// Cuenta repeticiones, de mayor a menor.
Map<String, int> conteo(Iterable<String> xs) {
  final m = <String, int>{};
  for (final x in xs) {
    m[x] = (m[x] ?? 0) + 1;
  }
  return Map.fromEntries(m.entries.toList()..sort((a, b) => b.value - a.value));
}

class Resumen extends StatelessWidget {
  const Resumen({super.key, required this.datos, required this.alElegirTema});
  final Datos datos;
  final void Function(String) alElegirTema;

  @override
  Widget build(BuildContext context) {
    final meses = <String, int>{};
    for (final n in datos.noticias.reversed) {
      final m = DateFormat('MMMM y').format(n.publicada);
      meses[m] = (meses[m] ?? 0) + 1;
    }
    final desde = DateFormat("d 'de' MMMM").format(datos.director.desde);
    final medios = conteo(datos.noticias.map((n) => n.medio)).entries.take(12);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Barras('Temas desde el $desde', conteo(datos.noticias.map((n) => n.tema)), alElegir: alElegirTema),
        _Barras('Temas en noticias sobre el director', conteo(datos.noticias.where((n) => n.sobreDirector).map((n) => n.tema))),
        _Barras('Noticias por mes', meses),
        _Barras('Medios con más noticias', Map.fromEntries(medios)),
      ],
    );
  }
}

class _Barras extends StatelessWidget {
  const _Barras(this.titulo, this.valores, {this.alElegir});
  final String titulo;
  final Map<String, int> valores;
  final void Function(String)? alElegir;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), c = t.colorScheme;
    final maximo = valores.values.fold(1, (a, b) => a > b ? a : b);
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            titulo,
            style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: c.primary),
          ),
          const SizedBox(height: 8),
          for (final e in valores.entries)
            InkWell(
              onTap: alElegir == null ? null : () => alElegir!(e.key),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(flex: 4, child: Text(e.key, style: t.textTheme.bodyMedium)),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 6,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: e.value / maximo,
                          child: Container(
                            height: 14,
                            decoration: BoxDecoration(
                              color: c.primary,
                              borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)),
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 52,
                      child: Text(
                        '${e.value}',
                        textAlign: TextAlign.right,
                        style: t.textTheme.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
