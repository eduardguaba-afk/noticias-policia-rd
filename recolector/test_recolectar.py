import unittest
from datetime import datetime, timezone
from recolectar import crear, leer_feed, tema

HOY = datetime(2026, 12, 1, tzinfo=timezone.utc)


def n(titulo, dom="cdn.com.do", resumen="", f=HOY):
    return crear(titulo, f"https://{dom}/x", "M", dom, resumen, f)


class Pruebas(unittest.TestCase):
    def test_temas(self):
        for t, esperado in {
            "Policía Nacional desvincula a 508 agentes por faltas graves": "Corrupción y disciplina",
            "Policía investiga por separado muerte de madre e hijo": "Seguridad ciudadana",
            "Policía Nacional celebra última misa de acción de gracias": "Institucional y otras",
            "Muere sargento mayor de la Policía durante operativo": "Agentes muertos o heridos",
            "Muere «Papa» tras resultar herido en enfrentamiento con agentes de la Policía": "Muertes y uso de la fuerza",
            "Director de la Policía visita a agente herido": "Agentes muertos o heridos",
            "Policía abate a “Come Sopa”": "Muertes y uso de la fuerza",
            "Danilo cuestiona muerte de jóvenes a manos de la Policía": "Muertes y uso de la fuerza",
            "Policía apresa a hombre señalado de matar a «El Pavo»": "Operativos y capturas",
        }.items():
            self.assertEqual(tema(t), esperado, t)

    def test_filtros(self):
        self.assertIsNotNone(n("Policía apresa a dos hombres en Moca"))
        self.assertIsNone(n("Policía Nacional apresa a dos", dom="latribuna.hn"))
        self.assertIsNone(n("Policía de Honduras captura a cinco"))
        self.assertIsNone(n("Protestas contra el Gobierno de Israel dejan 31 policías heridos"))
        self.assertIsNone(n("Abinader inaugura carretera"))
        self.assertIsNone(n("Policía Nacional informa", dom="facebook.com"))
        self.assertIsNone(n("Policía apresa a dos", f=datetime(2026, 8, 1, tzinfo=timezone.utc)))
        self.assertIsNone(crear("Policía informa", "javascript:alert(1)", "M", "cdn.com.do", "", HOY))

    def test_director(self):
        self.assertTrue(n("Rodríguez García visita destacamento policial")["sobre_director"])
        self.assertTrue(n("Director de la Policía responde críticas")["sobre_director"])
        self.assertFalse(n("Policía apresa a dos")["sobre_director"])

    def test_foto_del_rss(self):
        xml = b'''<rss xmlns:media="http://search.yahoo.com/mrss/"><channel>
        <item><title>Policia apresa a dos</title><link>https://cdn.com.do/a</link><pubDate>Tue, 01 Dec 2026 10:00:00 GMT</pubDate>
        <media:content url="https://cdn.com.do/f.jpg" medium="image"/></item>
        <item><title>Policia apresa a tres</title><link>https://cdn.com.do/b</link><pubDate>Tue, 01 Dec 2026 10:00:00 GMT</pubDate>
        <description>&lt;img src="http://cdn.com.do/insegura.jpg"&gt; texto</description></item></channel></rss>'''
        self.assertEqual([x["imagen"] for x in leer_feed(xml, "CDN")], ["https://cdn.com.do/f.jpg", ""])

    def test_google_quita_el_medio(self):
        xml = b"""<rss><channel><item><title>Polic&#237;a apresa a dos - CDN</title><link>https://news.google.com/a</link>
        <pubDate>Tue, 01 Dec 2026 10:00:00 GMT</pubDate><source url="https://cdn.com.do">CDN</source></item></channel></rss>"""
        x = list(leer_feed(xml))[0]
        self.assertEqual((x["titulo"], x["dominio"]), ("Policía apresa a dos", "cdn.com.do"))


if __name__ == "__main__":
    unittest.main()
