import 'dart:math';

import 'datos.dart';

/// Un hecho: una o varias notas que cuentan lo mismo, de la más nueva a la más vieja.
class Hecho {
  Hecho(this.notas);
  final List<Noticia> notas;

  Noticia get principal => notas.first;
  late final int medios = notas.map((n) => n.medio).toSet().length;
  late final bool sobreDirector = notas.any((n) => n.sobreDirector);

  /// Suma por cobertura, por mencionar al director y por el tema de más peso.
  late final int puntos = min(medios - 1, 5) * 3 + (sobreDirector ? 3 : 0) + notas.map((n) => pesoTema[n.tema] ?? 0).reduce(max);

  /// La nota que representa al hecho: la más nueva con foto o, si ninguna tiene, la más nueva.
  static Noticia portada(List<Noticia> notas) => notas.firstWhere((n) => n.imagen.isNotEmpty, orElse: () => notas.first);

  bool get importante => puntos >= 6;
}

const pesoTema = {
  'Muertes y uso de la fuerza': 6,
  'Agentes muertos o heridos': 6,
  'Corrupción y disciplina': 6,
  'Reforma y formación': 4,
  'Nombramientos': 4,
};

const _vacias = {
  'de', 'del', 'la', 'el', 'los', 'las', 'un', 'una', 'en', 'y', 'a', 'al', 'por', 'para', 'con', 'que', 'se', 'su',
  'sus', 'tras', 'lo', 'es', 'son', 'fue', 'ser', 'como', 'mas', 'sobre', 'entre', 'o', 'e', 'no', 'video', 'dice', //
};

/// Verbos distintos que los medios usan para lo mismo, ya recortados a 6 letras.
const _sinonimos = {
  'separa': 'desvin', 'separo': 'desvin', 'cancel': 'desvin',
  'arrest': 'apresa', 'captur': 'apresa', 'detien': 'apresa',
  'fallec': 'muere', 'muerto': 'muere', 'muerta': 'muere', 'muerte': 'muere', 'mueren': 'muere', //
};

/// Palabras del titular recortadas a 6 letras: «desvincula» y «desvinculados» cuentan como la misma.
Set<String> _raices(String titulo) =>
    sinTildes(titulo)
        .split(RegExp(r'[^a-z0-9]+'))
        .where((p) => p.length > 1 && !_vacias.contains(p))
        .map((p) => p.length > 6 ? p.substring(0, 6) : p)
        .map((p) => _sinonimos[p] ?? p)
        .toSet();

/// Agrupa titulares parecidos publicados con pocos días de diferencia. Las palabras raras
/// («Ecológica», «508») pesan mucho más que las comunes («policía», «agentes»).
List<Hecho> agrupar(List<Noticia> noticias, {double umbral = 0.44, int dias = 3}) {
  final orden = [...noticias]..sort((a, b) => b.publicada.compareTo(a.publicada));
  final raices = [for (final n in orden) _raices(n.titulo)];
  final frecuencia = <String, int>{};
  for (final r in raices) {
    for (final p in r) {
      frecuencia[p] = (frecuencia[p] ?? 0) + 1;
    }
  }
  double peso(String p) => pow(log((orden.length + 1) / frecuencia[p]!) + 0.1, 2).toDouble();
  final norma = [for (final r in raices) sqrt(r.fold(0.0, (s, p) => s + peso(p)))];
  double parecido(int a, int b) {
    var s = 0.0;
    for (final p in raices[a]) {
      if (raices[b].contains(p)) s += peso(p);
    }
    return s == 0 ? 0 : s / (norma[a] * norma[b]);
  }

  final grupos = <List<int>>[];
  for (var i = 0; i < orden.length; i++) {
    List<int>? mejor;
    var maximo = umbral;
    for (final g in grupos.reversed) {
      if (orden[g.last].publicada.difference(orden[i].publicada).inHours > dias * 24) continue;
      // Mitad la nota más parecida, mitad el promedio del grupo: evita encadenar hechos distintos.
      final ps = [for (final j in g) parecido(i, j)];
      final s = (ps.reduce(max) + ps.reduce((a, b) => a + b) / ps.length) / 2;
      if (s >= maximo) {
        maximo = s;
        mejor = g;
      }
    }
    mejor == null ? grupos.add([i]) : mejor.add(i);
  }
  return [
    for (final g in grupos) Hecho([for (final i in g) orden[i]]),
  ];
}

/// Deja en cada hecho solo las notas que pasan los filtros, en el orden de los hechos.
List<(Hecho, List<Noticia>)> visibles(List<Hecho> hechos, Set<Noticia> filtradas) => [
  for (final h in hechos)
    if (h.notas.where(filtradas.contains).toList() case final v when v.isNotEmpty) (h, v),
];

List<(Hecho, List<Noticia>)> porImportancia(List<(Hecho, List<Noticia>)> xs) =>
    xs.where((x) => x.$1.importante).toList()..sort((a, b) {
      final p = b.$1.puntos - a.$1.puntos;
      return p != 0 ? p : b.$1.principal.publicada.compareTo(a.$1.principal.publicada);
    });
