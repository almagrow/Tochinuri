# TochiNuri · web

Copia de la web publicada en https://tochinuri.es.

- `index.html`: la app completa.
- `legal.html`: aviso legal y privacidad.
- `config.js`: conexión con Supabase. La clave es pública y segura de compartir.
- `manifest.webmanifest`, `icons/`: para instalarla en el móvil.
- `sw.js`: para que abra rápido y sin conexión.
- `vendor/supabase-js-2.97.0.js`: la librería de Supabase, servida desde la propia web (antes venía de jsDelivr). Para actualizarla: `npm pack @supabase/supabase-js@X.Y.Z`, copiar `package/dist/umd/supabase.js` aquí con la versión en el nombre y cambiar la etiqueta `<script>` de `index.html` y `sw.js`.
- `_headers`: cabeceras de seguridad de Cloudflare Pages (política de contenido, no-cache del service worker…).
- `netlify.toml`: ajustes antiguos de Netlify (ya no se usa; su equivalente ahora es `_headers`).
- `supabase/schema.sql`: estructura COMPLETA de la base de datos (tablas, políticas, funciones, permisos y tarea programada), volcada de la real el 02/12/2026. Las migraciones `v99_*` y `v134_*` ya están incluidas; se conservan como histórico. Los secretos (`app_private.settings`) NO están y hay que ponerlos a mano.

Se publica sola: cada cambio subido al repositorio de GitHub `almagrow/Tochinuri` lo publica Cloudflare Pages (proyecto `tochinuri`).
