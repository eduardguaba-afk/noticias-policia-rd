import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:noticias_policia/datos.dart';
import 'package:noticias_policia/main.dart';

Noticia n(String t, String tema, int dia, {bool d = false}) => Noticia.deJson({
      'titulo': t, 'url': 'https://a.do', 'medio': 'CDN', 'resumen': '', 'tema': tema,
      'publicada': '2026-12-${dia.toString().padLeft(2, '0')}T12:00:00+00:00', 'sobre_director': d,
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

  for (final ancho in [360.0, 1200.0]) {
    testWidgets('vistas y búsqueda a $ancho px', (t) async {
      await initializeDateFormatting('es');
      t.view.physicalSize = Size(ancho, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final datos = Datos(lista, Director('Ernesto', 'Mayor general', DateTime.utc(2026, 8, 16), '557-26'), DateTime.utc(2026, 12, 28));
      await t.pumpWidget(MaterialApp(home: Inicio(cargador: () async => datos)));
      await t.pumpAndSettle();
      expect(find.text('Policía apresa a dos'), findsOneWidget);
      await t.tap(find.widgetWithText(SegmentedButton<int>, 'Director').first);
      await t.enterText(find.byType(TextField), 'zzz');
      await t.pumpAndSettle();
      expect(find.text('Ninguna noticia coincide con estos filtros.'), findsOneWidget);
      await t.tap(find.text('Resumen'));
      await t.pumpAndSettle();
      expect(find.text('Noticias por mes'), findsOneWidget);
    });
  }
}
