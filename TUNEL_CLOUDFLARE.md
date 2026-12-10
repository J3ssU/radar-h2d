# Probar Radar H2D por HTTPS con un túnel de Cloudflare

Sirve para usar la cámara y la PWA desde el teléfono sin desplegar. La app sigue corriendo en tu computadora; Cloudflare solo da una URL HTTPS temporal (`https://<nombre-aleatorio>.trycloudflare.com`). La URL cambia cada vez y la computadora debe seguir encendida.

Se usa **un solo túnel**, hacia el frontend. El servidor de desarrollo reenvía `/api` al backend local, así que no hay que tocar CORS ni `.env` cada vez.

## Pasos (PowerShell, tres ventanas)

1. Backend:
   ```powershell
   cd "$env:USERPROFILE\Desktop\radar-h2d\radar-backend"
   npm start
   ```
   Debe decir que corre en el puerto 3000 y que conectó a Supabase.

2. Frontend:
   ```powershell
   cd "$env:USERPROFILE\Desktop\radar-h2d\radar-frontend"
   npm run dev:pwa
   ```
   Abre `http://localhost:9200/`; compruébalo antes de seguir.

3. Túnel:
   ```powershell
   cloudflared tunnel --url http://localhost:9200
   ```
   Copia la línea `https://....trycloudflare.com` que muestra y ábrela en el teléfono o el navegador.

Si `cloudflared` no existe: `winget install --id Cloudflare.cloudflared` y abre una PowerShell nueva.

## Notas
- No pongas `QCLI_API_URL` en `radar-frontend/.env` para este modo (si está, tiene prioridad). Déjalo vacío o bórralo.
- Cualquiera con la URL puede ver la pantalla de login. Úsalo solo para pruebas y cierra el túnel con `Ctrl+C` al terminar. Usa cuentas de prueba, no datos reales de clientes si no hace falta.
- Si algo falla con 403 en `/api`, reinicia el frontend (`Ctrl+C` y `npm run dev:pwa`): el proxy se lee al arrancar.
- Esto es solo para pruebas. Para producción se necesita un despliegue real (ver CONTEXTO_Y_PROGRESO.md).
