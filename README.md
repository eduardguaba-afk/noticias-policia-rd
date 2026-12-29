# Monitor de noticias policiales RD

App web (Flutter) que reúne noticias de la Policía Nacional dominicana y de la gestión de su director actual. No es un sitio oficial.

## Usarla en este equipo

```powershell
python recolector/recolectar.py
flutter build web --release
python -m http.server 8095 --bind 127.0.0.1 --directory build/web
```

Abrir http://localhost:8095

## Conectar Supabase (gratis)

1. Crear un proyecto en https://supabase.com
2. En **SQL Editor**, pegar y ejecutar `supabase/esquema.sql`.
3. En los ajustes de claves API, copiar la URL del proyecto, la clave **publishable** y la clave **secret**.
   La clave secreta permite escribir: nunca va en la app ni en un archivo del repositorio.

## Publicarla con un link (GitHub Pages, gratis)

1. Crear un repositorio **público** en GitHub y subir esta carpeta a la rama `main`.
2. **Settings > Pages > Source: GitHub Actions**.
3. **Settings > Secrets and variables > Actions**: crear `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` y `SUPABASE_SECRET_KEY`.
   Sin ellos también funciona: la app lee `web/datos/noticias.json`.
4. En **Actions**, ejecutar «Recoger noticias y publicar». Después se repite cada 40 minutos.

El link queda como `https://USUARIO.github.io/REPOSITORIO/`. GitHub pausa las tareas programadas tras 60 días sin actividad en el repositorio.

## Si cambia el director

Editar `director` en `recolector/config.json` (nombre, fecha, decreto y patrones, sin tildes y en minúsculas) y ejecutar
`python recolector/recolectar.py --historico`. Las noticias anteriores se conservan, pero conservan también su marca de «director».

## Cómo decide qué es importante

`lib/hechos.dart` agrupa los titulares parecidos publicados con hasta 3 días de diferencia y suma puntos por grupo:
3 por cada medio adicional (hasta 15), 3 si menciona al director y 6 o 4 según el tema (`pesoTema`). Entra con 6 o más.

## Límites

- Recoge lo que publican los RSS y Google Noticias (máximo 100 resultados por consulta). No garantiza el 100 % de las noticias.
- No recoge publicaciones de Facebook, Instagram, X, TikTok ni YouTube.
- Los temas se asignan por palabras clave del titular.
