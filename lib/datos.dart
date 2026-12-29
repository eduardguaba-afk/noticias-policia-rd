import 'dart:convert';

import 'package:http/http.dart' as http;

import 'hechos.dart';

/// Se pasan al compilar con --dart-define. Sin ellas la app lee datos/noticias.json.
const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseClave = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

class Noticia {
  Noticia(this.titulo, this.url, this.medio, this.resumen, this.publicada, this.tema, this.sobreDirector, {this.imagen = ''})
    : _busqueda = sinTildes('$titulo $medio $resumen');

  factory Noticia.deJson(Map<String, dynamic> j) => Noticia(
    j['titulo'] as String,
    j['url'] as String,
    j['medio'] as String,
    j['resumen'] as String? ?? '',
    DateTime.parse(j['publicada'] as String).toUtc().subtract(const Duration(hours: 4)), // hora dominicana
    j['tema'] as String,
    j['sobre_director'] as bool,
    imagen: j['imagen'] as String? ?? '',
  );

  final String titulo, url, medio, resumen, tema, imagen;
  final DateTime publicada;
  final bool sobreDirector;
  final String _busqueda;

  DateTime get dia => DateTime.utc(publicada.year, publicada.month, publicada.day);
  bool contiene(String texto) => sinTildes(texto).split(' ').every(_busqueda.contains);
}

class Director {
  Director(this.nombre, this.rango, this.desde, this.decreto);
  final String nombre, rango, decreto;
  final DateTime desde;
}

class Datos {
  Datos(this.noticias, this.director, this.actualizado);
  final List<Noticia> noticias;
  final Director director;
  final DateTime actualizado;
  late final List<Hecho> hechos = agrupar(noticias);
}

String sinTildes(String t) {
  const de = 'áéíóúüñ', a = 'aeiouun';
  var r = t.toLowerCase().trim();
  for (var i = 0; i < de.length; i++) {
    r = r.replaceAll(de[i], a[i]);
  }
  return r;
}

DateTime hoyRD() {
  final a = DateTime.now().toUtc().subtract(const Duration(hours: 4));
  return DateTime.utc(a.year, a.month, a.day);
}

List<Noticia> filtrar(
  List<Noticia> todas, {
  String texto = '',
  String? tema,
  String? medio,
  int? dias,
  bool soloDirector = false,
  DateTime? hoy,
}) {
  final limite = dias == null ? null : (hoy ?? hoyRD()).subtract(Duration(days: dias - 1));
  return todas
      .where(
        (n) =>
            (!soloDirector || n.sobreDirector) &&
            (tema == null || n.tema == tema) &&
            (medio == null || n.medio == medio) &&
            (limite == null || !n.dia.isBefore(limite)) &&
            (texto.trim().isEmpty || n.contiene(texto)),
      )
      .toList();
}

Future<dynamic> _json(Uri u, [Map<String, String>? cabeceras]) async {
  final r = await http.get(u, headers: cabeceras).timeout(const Duration(seconds: 25));
  if (r.statusCode != 200 && r.statusCode != 206) throw Exception('Respuesta ${r.statusCode}');
  return jsonDecode(utf8.decode(r.bodyBytes));
}

/// Huella del código con que se compiló la app; vacía al probar en local.
const version = String.fromEnvironment('VERSION');

/// Dirección para abrir la versión publicada si es más nueva que esta, o null.
/// Con `?v=` en la dirección el navegador no puede usar la copia que tenía guardada.
Uri? direccionNueva(Uri actual, String propia, String publicada) =>
    propia.isEmpty || publicada.isEmpty || publicada == propia || actual.queryParameters['v'] == publicada
    ? null
    : actual.replace(queryParameters: {'v': publicada});

Future<Uri?> buscarVersionNueva() async {
  if (version.isEmpty) return null;
  final r = await http.get(Uri.base.resolve('version.txt?t=${DateTime.now().millisecondsSinceEpoch}'));
  return r.statusCode == 200 ? direccionNueva(Uri.base, version, r.body.trim()) : null;
}

Future<Datos> cargar() async {
  final archivo = await _json(
    Uri.base.resolve('datos/noticias.json?t=${DateTime.now().millisecondsSinceEpoch ~/ 60000}'),
  ) as Map<String, dynamic>;
  final d = archivo['director'] as Map<String, dynamic>;
  var filas = archivo['noticias'] as List;
  var actualizado = DateTime.parse(archivo['actualizado'] as String);
  if (supabaseUrl.isNotEmpty && supabaseClave.isNotEmpty) {
    filas = [];
    // Supabase entrega hasta 1000 filas por petición.
    for (var desde = 0; ; desde += 1000) {
      final pagina = await _json(
        Uri.parse('$supabaseUrl/rest/v1/noticias?select=*&order=publicada.desc,id&limit=1000&offset=$desde'),
        {'apikey': supabaseClave},
      ) as List;
      filas.addAll(pagina);
      if (pagina.length < 1000) break;
    }
    for (final f in filas) {
      final r = DateTime.parse((f as Map)['recogida'] as String);
      if (r.isAfter(actualizado)) actualizado = r;
    }
  }
  return Datos(
    [for (final f in filas) Noticia.deJson(f as Map<String, dynamic>)],
    Director(d['nombre'] as String, d['rango'] as String, DateTime.parse('${d['desde']}T00:00:00Z'), d['decreto'] as String),
    actualizado.toUtc().subtract(const Duration(hours: 4)),
  );
}
