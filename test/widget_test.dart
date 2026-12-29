import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:noticias_policia/datos.dart';
import 'package:noticias_policia/hechos.dart';
import 'package:noticias_policia/main.dart';

Noticia n(String t, String tema, int dia, {bool d = false, String medio = 'CDN'}) => Noticia.deJson({
  'titulo': t,
  'url': 'https://a.do',
  'medio': medio,
  'resumen': '',
  'tema': tema,
  'publicada': '2026-12-${dia.toString().padLeft(2, '0')}T12:00:00+00:00',
  'sobre_director': d,
});
final lista = [
  n('Director visita Azua', 'Institucional y otras', 28, d: true),
  n('Policía apresa a dos', 'Operativos y capturas', 27),
  n('Policía separa agentes', 'Corrupción y disciplina', 10),
];

void main() {
  test('filtra por texto sin tildes, tema, fecha y director', () {
    final hoy = DateTime.utc(2026, 12, 28);
    expect(filtrar(lista, texto: 'policia APRESA').length, 1);
    expect(filtrar(lista, tema: 'Corrupción y disciplina').length, 1);
    expect(filtrar(lista, dias: 1, hoy: hoy).length, 1);
    expect(filtrar(lista, dias: 7, hoy: hoy).length, 2);
    expect(filtrar(lista, soloDirector: true).single.titulo, 'Director visita Azua');
  });

  test('agrupa el mismo hecho y ordena por importancia', () {
    final h = agrupar([
      n('Policía desvincula a 508 agentes por corrupción', 'Corrupción y disciplina', 21),
      n('Separan a 508 policías por faltas y corrupción', 'Corrupción y disciplina', 21, medio: 'Acento'),
      n('Policía destruye armas incautadas en Azua', 'Operativos y capturas', 21),
      n('Policía aclara horario de aguinaldos navideños', 'Institucional y otras', 22),
      n('Policía desvincula a 508 agentes por corrupción', 'Corrupción y disciplina', 2),
    ]);
    expect(h.map((x) => x.notas.length).toList()..sort(), [1, 1, 1, 2]); // el del día 2 queda aparte
    final imp = porImportancia([for (final x in h) (x, x.notas)]);
    expect(imp.length, 2);
    expect(imp.first.$1.medios, 2);
  });

  test('la portada es la nota más nueva con foto', () {
    final sin = n('A', 'x', 2),
        con = Noticia('B', 'https://b.do', 'CDN', '', DateTime.utc(2026), 'x', false, imagen: 'https://b.do/f.jpg');
    expect(Hecho.portada([sin, con]), con);
    expect(Hecho.portada([sin]), sin);
  });

  test('detecta una versión publicada más nueva sin entrar en bucle', () {
    final u = Uri.parse('https://x.github.io/app/');
    expect(direccionNueva(u, 'a', 'b').toString(), 'https://x.github.io/app/?v=b');
    expect(direccionNueva(u, 'a', 'a'), null);
    expect(direccionNueva(Uri.parse('https://x.github.io/app/?v=b'), 'a', 'b'), null);
    expect(direccionNueva(u, '', 'b'), null);
  });

  testWidgets('trae noticias nuevas sola cada 5 minutos', (t) async {
    await initializeDateFormatting('es');
    t.view.physicalSize = const Size(1200, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var veces = 0;
    Datos datos() => Datos(
      veces++ == 0 ? [lista[2]] : lista,
      Director('Ernesto', 'Mayor general', DateTime.utc(2026, 8, 16), '557-26'),
      DateTime.utc(2026, 12, 28),
    );
    await t.pumpWidget(MaterialApp(home: Inicio(cargador: () async => datos())));
    await t.pumpAndSettle();
    await t.tap(find.text('Todas'));
    await t.pumpAndSettle();
    expect(find.text('Policía apresa a dos'), findsNothing);
    await t.pump(const Duration(minutes: 5));
    await t.pumpAndSettle();
    expect(find.text('Policía apresa a dos'), findsOneWidget);
  });

  for (final ancho in [360.0, 1200.0]) {
    testWidgets('vistas y búsqueda a $ancho px', (t) async {
      await initializeDateFormatting('es');
      t.view.physicalSize = Size(ancho, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final datos = Datos(
        lista,
        Director('Ernesto', 'Mayor general', DateTime.utc(2026, 8, 16), '557-26'),
        DateTime.utc(2026, 12, 28),
      );
      await t.pumpWidget(MaterialApp(home: Inicio(cargador: () async => datos)));
      await t.pumpAndSettle();
      expect(find.text(departamento), findsOneWidget);
      await t.tap(find.text('Todas'));
      await t.pumpAndSettle();
      expect(find.text('Policía apresa a dos'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'zzz');
      await t.pumpAndSettle();
      expect(find.text('Ninguna noticia coincide con estos filtros.'), findsOneWidget);
      await t.ensureVisible(find.text('Resumen'));
      await t.tap(find.text('Resumen'));
      await t.pumpAndSettle();
      expect(find.text('Noticias por mes'), findsOneWidget);
    });
  }
}
