"""Recoge noticias de la Policía Nacional dominicana. Solo usa la librería estándar.

  python recolector/recolectar.py               -> últimos 3 días
  python recolector/recolectar.py --historico   -> desde que asumió el director actual
  python recolector/recolectar.py --fotos       -> además busca las fotos de todas las noticias guardadas

Guarda en web/datos/noticias.json y, si existen SUPABASE_URL y
SUPABASE_SECRET_KEY como variables de entorno, también en Supabase.
"""
import argparse, hashlib, html, json, os, re, sys, time, unicodedata
import urllib.error, urllib.parse, urllib.request
from concurrent.futures import ThreadPoolExecutor
import xml.etree.ElementTree as ET
from datetime import date, datetime, timedelta, timezone
from email.utils import parsedate_to_datetime
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
CFG = json.loads((RAIZ / "recolector/config.json").read_text(encoding="utf-8"))
SALIDA = RAIZ / "web/datos/noticias.json"


def plano(t):
    t = unicodedata.normalize("NFD", t.lower())
    return "".join(c for c in t if unicodedata.category(c) != "Mn")


# Se evalúan en orden: gana el primer tema que coincide con el titular (sin tildes, en minúsculas).
AGENTE = r"(agentes?|policias|un policia|el policia|al? policia|sargento|cabo|raso|(sub|primer |segundo )?teniente|capitan|coronel|exagente)"
TEMAS = [(n, re.compile(p)) for n, p in [
    ("Corrupción y disciplina",
     r"\bdesvincul|\bcorrup|faltas (muy )?graves|(?<!por )\bsepara(n|do|dos|cion)?\b|\bdestitu|\bcancela(n|dos?)\b|\bsoborn|asuntos internos|"
     r"\bsuspend|\bexpuls|\bcobr(o|aba|aban|ar)\b.*\b(dinero|peaje)|"
     rf"(investigan?|apresan?|arrestan?|condenan?|coercion|prision|acusan?|imputan?|someten?)\b.{{0,30}}\b{AGENTE}\b|"
     rf"\b{AGENTE}\b.{{0,25}}\b((acusad|imputad|condenad|investigad|pres|sometid)[oa]s?\b)"),
    ("Agentes muertos o heridos",
     r"^(?!.*enfrenta\w* (con|a) (agentes|policias|la policia))(?:.*?)(?:"
     rf"\b(muere|mueren|fallece|fallecen|asesinan?|matan|hieren|heridos?|muerte del?|sepultan|atacan)\b.{{0,25}}\b{AGENTE}\b|"
     rf"\b{AGENTE}\b.{{0,30}}\b(heridos?|herida|asesinad[oa]s?|fallecid[oa]s?|fallece|muere|muert[oa]s?|caidos?)\b)"),
    ("Muertes y uso de la fuerza",
     r"\babat|intercambio de disparos|\benfrentamientos?\b|\benfrent(ar|arse|o|aron)\b.*(polici|agentes|\bpn\b)|\batrincher|avenida ecologica|"
     r"\bejecuci(on|ones)\b|extrajudicial|\babusos?\b|brutalidad|uso de la fuerza|exceso policial|clave 29|"
     r"ca(e|ido|idos) (ante|abatid)|enfrentamiento con (agentes|policias|la policia)|(polici|agentes|\bpn\b).{0,25}\b(mata|mato|matan|mataron|ultima (?:al?|un|dos|tres|supuestos?|presuntos?)|ultiman|ultimo a|ultimado|hiere|hirio)\b|"
     r"\b(muere|mueren|muert[oa]s?|ultimad[oa]s?)\b.{0,30}\b(por|ante|durante|manos).{0,20}(polici|agentes|\bpn\b)|\bmuertes?\b.{0,30}a manos"),
    ("Operativos y capturas",
     r"\bapres|\barrest|\bdetien|\bdeten|\bcaptur|\bocupan?\b|\bincaut|\boperativ|\ballana|\bdesmantel|\brecupera|\bpersigue|"
     r"\bbusca(n|dos?)?\b|\bse entrega|\bdrogas?\b|\barmas?\b|\bpatrull|\bdespliegue|navidad segura|\bdecomis"),
    ("Reforma y formación",
     r"\breforma|ley organica|\bsalari|\bsueldo|\bpension|\bcadetes?\b|\bacademia|\bgradua|\bcapacita|\bformacion|camaras corporales|\bbodycam|\baspirantes"),
    ("Nombramientos",
     r"\bdesigna|\bnombra|nuev[oa]s? (jefe|director|vocer|comandante)|\bjuramenta|\bascen(so|sos|did|der|dio)|\brotaci|\basume\b|\brenuncia"),
    ("Seguridad ciudadana",
     r"\bseguridad|\bhomicid|\bcriminal|\bdelincuen|\basalt|\batrac|\brobos?\b|\bviolen|fuerza de tarea|\bmatan?\b|\bmuert|\basesin|\binvestiga|\bdesaparec"),
]]


def tema(titulo):
    t = plano(titulo)
    return next((n for n, p in TEMAS if p.search(t)), "Institucional y otras")


EXTRANJERO = re.compile(
    r"hondur|urugua|panam|colombi|ecuador|\bperu|bolivi|paragua|nicaragu|guatemal|salvador(?!\s+(ramos|cedeno))|"
    r"mexic|argentin|\bchile|venezol|venezuela|espan|haitiana? de policia|policia (nacional )?de haiti|puerto rico|"
    r"\bbrasil|\bfrancia|filipin|nueva york|miami|costa rica|\bcuba"
)
# Policías de otros países que actúan contra dominicanos: tampoco interesan.
AJENO = re.compile(r"\bbronx|nueva york|\bnypd|\bsoria\b|\bmadrid|\bisrael|\bgaza\b|\bucrania|barcelona|policia (nacional )?(espanola|de espana)")
DIRECTOR = [re.compile(p) for p in CFG["director"]["patrones"]]
CARGO = re.compile(r"(director|jefe)( general)? (de la|de|pn) ?(policia|uniformada|pn\b)|director (de la )?pn\b")


def limpiar(t):
    t = re.sub(r"<[^>]+>", " ", html.unescape(t or ""))
    return re.sub(r"\s+", " ", html.unescape(t)).strip()


def descargar(url, intentos=3):
    ultimo = None
    for i in range(intentos):
        try:
            pet = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (compatible; RSSReader/1.0)"})
            with urllib.request.urlopen(pet, timeout=30) as r:
                return r.read()
        except (urllib.error.URLError, TimeoutError, ConnectionError) as e:
            ultimo = e
            time.sleep((15 if getattr(e, "code", 0) == 429 else 2) * (i + 1))
    raise ultimo


def dominio(url):
    return (urllib.parse.urlparse(url).hostname or "").removeprefix("www.")


def es_de(dom, lista):
    return any(dom == d or dom.endswith("." + d) for d in lista)


def fecha(t):
    try:
        f = parsedate_to_datetime(t)
    except (TypeError, ValueError):
        try:
            f = datetime.fromisoformat((t or "").replace("Z", "+00:00"))
        except ValueError:
            return None
    if f.tzinfo is None:
        f = f.replace(tzinfo=timezone.utc)
    return f.astimezone(timezone.utc)


def identificador(titulo, dom):
    clave = re.sub(r"\W+", " ", plano(titulo)).strip() + "|" + dom
    return hashlib.sha256(clave.encode()).hexdigest()[:20]


def foto_valida(u):
    u = html.unescape(u or "").strip()
    return u if u.startswith("https://") and not re.search(r"\.(gif|svg)(\?|$)|logo|avatar|emoji", u, re.I) else ""


def foto_de_item(it):
    """La primera foto que trae la nota en el RSS (media:*, enclosure o <img> del texto)."""
    for e in it.iter():
        etiqueta = e.tag.rsplit("}", 1)[-1]
        if etiqueta in ("content", "thumbnail", "enclosure") and e.get("url") and \
                not (e.get("type") or e.get("medium") or "image").startswith(("video", "audio")):
            if f := foto_valida(e.get("url")):
                return f
    for e in it.iter():
        if m := re.search(r'<img[^>]+src=["\']([^"\']+)', e.text or ""):
            if f := foto_valida(m[1]):
                return f
    return ""


def crear(titulo, url, medio, dom, resumen, publicada, imagen=""):
    """Devuelve la noticia clasificada, o None si no trata de la Policía dominicana."""
    if not url.startswith(("http://", "https://")) or not titulo or not publicada:
        return None
    if es_de(dom, CFG["dominios_excluidos"]):
        return None
    t, r = plano(titulo), plano(resumen)
    todo = f"{t} {r}"
    dominicana = "dominican" in todo or bool(re.search(r"\brd\b", todo))
    if not (dom.endswith(".do") or es_de(dom, CFG["dominios_dominicanos"]) or dominicana):
        return None
    if AJENO.search(t) or EXTRANJERO.search(t) and not dominicana:
        return None
    nombra = any(p.search(todo) for p in DIRECTOR)
    oficial = dom == "policianacional.gob.do"
    if not (oficial or nombra or re.search(r"polici|\bpn\b|uniformad", t) or "policia nacional" in r):
        return None
    if publicada.date() < date.fromisoformat(CFG["director"]["desde"]):
        return None
    if publicada > datetime.now(timezone.utc) + timedelta(hours=12):
        return None
    return {
        "id": identificador(titulo, dom),
        "titulo": titulo, "url": url, "medio": medio, "dominio": dom,
        "resumen": resumen if len(resumen) <= 220 else resumen[:220].rsplit(" ", 1)[0] + "…",
        "publicada": publicada.isoformat(),
        "imagen": imagen,
        "tema": tema(titulo),
        "sobre_director": nombra or bool(CARGO.search(t)),
    }


MEDIOS = {plano(k): v for k, v in CFG["nombres_medios"].items()}


def leer_feed(xml, medio=None):
    for it in ET.fromstring(xml.strip()).iter("item"):
        titulo = limpiar(it.findtext("title"))
        url = (it.findtext("link") or "").strip()
        f = fecha(it.findtext("pubDate"))
        if medio:
            n = crear(titulo, url, medio, dominio(url), limpiar(it.findtext("description")), f, foto_de_item(it))
        else:  # Google Noticias: el titular termina en " - Medio" y <source> trae el dominio
            s = it.find("source")
            if s is None:
                continue
            nombre = limpiar(s.text)
            titulo = titulo.removesuffix(" - " + nombre)
            titulo = re.sub(r"\s+[–-]\s+Inicio$", "", titulo)
            n = crear(titulo, url, MEDIOS.get(plano(nombre), nombre), dominio(s.get("url", "")), "", f)
        if n:
            yield n


def google(consulta):
    q = urllib.parse.urlencode({"q": consulta, "hl": "es-419", "gl": "DO", "ceid": "DO:es-419"})
    return "https://news.google.com/rss/search?" + q


def fuentes(historico):
    if historico:
        d, hoy = date.fromisoformat(CFG["director"]["desde"]), date.today()
        while d <= hoy:
            # Tramos de 4 días: Google devuelve como máximo 100 resultados por consulta.
            fin = d + timedelta(days=4)
            for b in CFG["busquedas"]:
                yield f"Google {d} {b}", google(f"{b} after:{d - timedelta(days=1)} before:{fin}"), None
            d = fin
    else:
        for b in CFG["busquedas"]:
            yield f"Google {b}", google(f"{b} when:3d"), None
    for medio, url in CFG["rss"].items():  # al final: su enlace directo reemplaza al de Google
        yield medio, url, medio


SEGUNDOS_POR_SITIO = 45  # un medio lento no debe frenar al resto


def fotos_de_sitio(sitio, faltan, desde):
    """Fotos y enlaces directos de un medio hecho en WordPress, por su interfaz pública."""
    halladas, dom = {}, sitio.removeprefix("www.")
    limite = time.monotonic() + SEGUNDOS_POR_SITIO
    for pagina in range(1, 61):
        q = urllib.parse.urlencode({"search": "polic", "per_page": 100, "page": pagina, "after": f"{desde}T00:00:00",
                                    "_embed": "wp:featuredmedia", "_fields": "title,link,_links,_embedded"})
        try:
            notas = json.loads(descargar(f"https://{sitio}/wp-json/wp/v2/posts?{q}", intentos=1))
        except (OSError, ValueError) as e:
            if getattr(e, "code", 0) != 400:  # 400: ya no hay más páginas
                print(f"FALLO fotos {dom}: {e}", file=sys.stderr)
            break
        if not isinstance(notas, list):
            print(f"FALLO fotos {dom}: respuesta inesperada", file=sys.stderr)
            break
        for n in notas:
            try:
                titulo = n["title"]  # casi siempre {"rendered": ...}; El Nuevo Diario envía solo el texto
                i = identificador(limpiar(titulo["rendered"] if isinstance(titulo, dict) else titulo), dom)
                if i not in faltan:
                    continue
                m = (n.get("_embedded", {}).get("wp:featuredmedia") or [{}])[0]
                tamanos = (m.get("media_details") or {}).get("sizes") or {}
                mejor = next((tamanos[t]["source_url"] for t in ("medium", "medium_large") if t in tamanos), m.get("source_url"))
                halladas[i] = foto_valida(mejor), n["link"]
            except (KeyError, TypeError, AttributeError, IndexError):
                continue  # una nota con formato raro no debe detener al resto
        if len(notas) < 100 or len(halladas) == len(faltan) or time.monotonic() > limite:
            break
    print(f"  {dom}: {len(halladas)} de {len(faltan)} fotos, {pagina} páginas")
    return halladas


def completar_fotos(noticias, todas_las_fechas):
    desde = CFG["director"]["desde"] if todas_las_fechas else str(date.today() - timedelta(days=3))
    faltan = {d: {n["id"] for n in noticias if n["dominio"] == d.removeprefix("www.") and not n["imagen"] and n["publicada"][:10] >= desde}
              for d in CFG["fotos_wordpress"]}
    with ThreadPoolExecutor(6) as hilos:
        partes = hilos.map(lambda d: fotos_de_sitio(d, faltan[d], desde), [d for d in faltan if faltan[d]])
        halladas = {i: v for p in partes for i, v in p.items()}
    for n in noticias:
        if n["id"] in halladas:
            n["imagen"], enlace = halladas[n["id"]]
            if enlace.startswith("https://"):
                n["url"] = enlace
    print(f"Fotos: {sum(bool(n['imagen']) for n in noticias)} de {len(noticias)} noticias.")


def subir(noticias):
    base, clave = os.environ.get("SUPABASE_URL", "").rstrip("/"), os.environ.get("SUPABASE_SECRET_KEY", "")
    if not (base and clave):
        print("Supabase: sin configurar, solo se guardó el archivo local.")
        return
    cab = {"apikey": clave, "Content-Type": "application/json", "Prefer": "resolution=merge-duplicates,return=minimal"}
    if clave.startswith("eyJ"):  # las claves antiguas (service_role) son JWT y van también aquí
        cab["Authorization"] = "Bearer " + clave
    for i in range(0, len(noticias), 500):
        pet = urllib.request.Request(f"{base}/rest/v1/noticias?on_conflict=id", method="POST",
                                     data=json.dumps(noticias[i:i + 500]).encode(), headers=cab)
        try:
            urllib.request.urlopen(pet, timeout=60).close()
        except urllib.error.HTTPError as e:
            sys.exit(f"Supabase rechazó los datos ({e.code}): {e.read().decode(errors='replace')[:400]}")
    print(f"Supabase: {len(noticias)} noticias guardadas.")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--historico", action="store_true")
    ap.add_argument("--fotos", action="store_true")
    opciones = ap.parse_args()
    historico = opciones.historico
    previas = json.loads(SALIDA.read_text(encoding="utf-8"))["noticias"] if SALIDA.exists() else []
    todas = {n["id"]: {"imagen": "", **n, "tema": tema(n["titulo"]),
                       "medio": MEDIOS.get(plano(n["medio"]), n["medio"])} 
             for n in previas if not AJENO.search(plano(n["titulo"]))}  # aplica las reglas vigentes
    antes, fallos = len(todas), []
    lista_fuentes = list(fuentes(historico))
    total = len(lista_fuentes)
    # Pocos hilos a la vez para no saturar a Google. Se procesan en el orden original.
    with ThreadPoolExecutor(2) as hilos:
        descargas = [hilos.submit(descargar, url) for _, url, _ in lista_fuentes]
    for (nombre, _, medio), d in zip(lista_fuentes, descargas):
        try:
            for n in leer_feed(d.result(), medio):
                vieja = todas.get(n["id"])
                if vieja and "news.google.com" in n["url"] and "news.google.com" not in vieja["url"]:
                    continue  # no cambiar un enlace directo por uno de Google
                if vieja and not n["imagen"]:
                    n["imagen"] = vieja["imagen"]
                todas[n["id"]] = n
        except (OSError, ET.ParseError) as e:
            fallos.append(f"{nombre}: {e}")
    for f in fallos:
        print("FALLO", f, file=sys.stderr)
    if len(fallos) == total:
        sys.exit("Ninguna fuente respondió; no se cambió nada.")
    lista = sorted(todas.values(), key=lambda n: (n["publicada"], n["id"]), reverse=True)
    completar_fotos(lista, historico or opciones.fotos)
    d = {k: v for k, v in CFG["director"].items() if k != "patrones"}
    SALIDA.parent.mkdir(parents=True, exist_ok=True)
    SALIDA.write_text(json.dumps({"actualizado": datetime.now(timezone.utc).isoformat(), "director": d,
                                  "noticias": lista}, ensure_ascii=False, indent=0), encoding="utf-8")
    print(f"{len(lista)} noticias ({len(lista) - antes} nuevas), {len(fallos)} de {total} fuentes fallaron.")
    subir(lista)


if __name__ == "__main__":
    main()
