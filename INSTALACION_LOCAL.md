# Instalación local de Radar H2D

Esta guía es para ejecutar Radar H2D en Windows desde una copia de GitHub. La interfaz y la API se abren solo en la computadora local. Los registros siguen guardados en Supabase, por lo que se necesita conexión a internet.

## Requisitos

- Acceso al repositorio de GitHub `J3ssU/radar-h2d`.
- Node.js 22.12 o superior de la rama 22, Node.js 24 o Node.js 26.
- Las variables de conexión del backend, entregadas por un canal privado.
- Un usuario habilitado para iniciar sesión en Radar H2D. Ser miembro de la organización Supabase no crea automáticamente un usuario de la aplicación.

Comprueba Node.js y npm en PowerShell:

```powershell
node --version
npm --version
```

## Descargar el proyecto

En PowerShell, elige una carpeta de trabajo y clona el repositorio:

```powershell
cd "$env:USERPROFILE\Desktop"
git clone https://github.com/J3ssU/radar-h2d.git
cd radar-h2d
```

Si GitHub rechaza el acceso, solicita acceso al repositorio; el acceso a la organización Supabase no concede por sí solo acceso a GitHub.

## Configurar el backend y Supabase

El archivo `.env` real no está incluido en GitHub. Coloca el `.env` que recibiste de forma privada en:

```text
radar-backend\.env
```

Debe contener las variables usadas por el backend: `DATABASE_URL`, `SUPABASE_URL` y `SUPABASE_PUBLISHABLE_KEY`. La plantilla `radar-backend\.env.example` muestra sus nombres y formato. No pegues los valores en este documento, en GitHub ni en una captura.

`MIGRATION_DATABASE_URL`, si estuviera en el archivo recibido, solo se necesita para tareas de migración; no es necesaria para iniciar la aplicación. No ejecutes migraciones salvo que el responsable del proyecto lo haya indicado.

## Instalar dependencias

Abre PowerShell en la raíz del proyecto (`radar-h2d`) y ejecuta:

```powershell
cd radar-backend
npm install
cd ..\radar-frontend
npm install
```

## Iniciar la aplicación

Abre **dos ventanas** de PowerShell y deja ambas abiertas mientras uses Radar H2D.

En la primera ventana, inicia el backend:

```powershell
cd "$env:USERPROFILE\Desktop\radar-h2d\radar-backend"
npm start
```

Espera a que indique que el servidor corre en el puerto `3000` y que la conexión a Supabase fue exitosa.

En la segunda ventana, inicia el frontend:

```powershell
cd "$env:USERPROFILE\Desktop\radar-h2d\radar-frontend"
npm run dev:pwa
```

Abre esta dirección en la misma computadora:

```text
http://localhost:9200/
```

Para detener los servidores, presiona `Ctrl+C` en cada ventana. Si la computadora se apaga, vuelve a ejecutar los comandos de inicio.

## Problemas comunes

- **No conecta con Supabase:** confirma que el `.env` esté en `radar-backend`, que sus valores sean válidos y que la computadora tenga internet. No compartas el contenido del archivo para pedir ayuda.
- **`Failed to fetch`:** confirma que el backend sigue abierto en la primera ventana y reinícialo después de cualquier cambio al `.env`.
- **No se encuentra una dependencia:** vuelve a ejecutar `npm install` dentro de la carpeta del proyecto que presenta el error.
- **No inicia sesión:** verifica que se esté usando una cuenta habilitada en Radar H2D; ser miembro de Supabase no crea esa cuenta.

## Manejo de credenciales

Cada desarrollador conserva su propio `radar-backend\.env` local. Nunca lo agregues a Git ni envíes sus valores en mensajes o capturas. Si una contraseña se expone, debe rotarse y actualizarse en el archivo local.
