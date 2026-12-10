# Radar H2D — Contexto, progreso y siguientes pasos

Actualizado: 03/12/2026

## 1. Qué es el proyecto

Sistema web para una empresa de rastreo vehicular GPS en Santa Cruz, Bolivia. Reemplaza el control en Excel por una plataforma que gestiona:

- inventario de equipos GPS y SIM,
- clientes y vencimiento de contratos,
- renovaciones y cobranza (a futuro: pagos por QR).

Equipo de 2 integrantes, SCRUM con sprints semanales, entrega objetivo: noviembre 2026.

## 2. Stack y estructura

| Parte | Tecnología |
|---|---|
| Frontend (`radar-frontend`) | Quasar (Vue 3, JavaScript), q-table, hash router |
| Backend (`radar-backend`) | Node.js + Express, librería `pg` |
| Base de datos | Supabase (proyecto `Radar_H2D`, id `onmnmuyjlumdxiiusiqr`), esquema `radar` |
| Repositorio | https://github.com/J3ssU/radar-h2d (rama `main`) |
| Copia original | `C:\Users\j3ss\Desktop\Radar H2D` (con cambios locales preexistentes) |
| Copia limpia de trabajo | `C:\Users\j3ss\Desktop\Radar H2D Inventario` (rama remota `main`; usada para probar los cambios recientes) |

Cómo correrlo en local:

1. `git pull`
2. Backend: `cd radar-backend` → `npm start` (usa `DATABASE_URL` del `.env`, ver `.env.example`; escucha en `http://localhost:3000`)
3. Frontend normal: `cd radar-frontend` → `npm run dev`.
4. PWA: `cd radar-frontend` → `npm run dev:pwa` (en esta configuración abre en `http://localhost:9200`). Instalar también dependencias PWA con `cd src-pwa` → `npm install`.
5. Desde un teléfono en la misma Wi-Fi, abrir la URL de red que muestra Quasar. Configurar `QCLI_API_URL=http://<IP-de-la-PC>:3000/api` en `radar-frontend/.env` y `CORS_ORIGIN=http://<IP-de-la-PC>:<puerto-frontend>` en `radar-backend/.env`. Si se cambia `.env`, reiniciar el proceso que lee esa variable.
6. La cámara funciona en contexto seguro: localhost en la PC o HTTPS. Una URL HTTP con IP local permite probar el dashboard y la captura manual, pero el navegador del teléfono bloquea la cámara; para escanear desde móvil se requiere servir la PWA por HTTPS.

## 3. Base de datos (esquema `radar`)

Tablas: `registros_gps` (tabla principal, una fila por equipo), `importaciones`, `organizaciones`, `historial_mensual`, `solicitudes_cobro`, `pagos_confirmados`. Vista: `revision_modelos`.

Datos importados de Excel de 3 organizaciones:

- **FREMAR** (~1.908 equipos): una fila por equipo, sin nombre de cliente, documento, teléfono ni fecha de fin de contrato. Tiene historial de pago mensual en `historial_mensual` (CANCELADO, FALTA PAGAR, FALTA PAGAR 2, ACTIVADO, INACTIVOS).
- **RADAR GPS** (~1.395) y **PEDIDOS YA** (~52): sí traen datos del cliente y `fecha_fin_contrato`.

Estados de renovación 2026 (`estado_renovacion_2026`): RENOVADO (311), COBRAR (150), NO RENOVO (420), más valores basura (`***`).

Detalles técnicos relevantes:

- "Hoy" se calcula en hora de La Paz: `(now() at time zone 'America/La_Paz')::date` (Supabase está en UTC).
- **Seguridad:** RLS está activado en las tablas del esquema. El backend usa `radar_app` y fija las claims de Supabase Auth en cada transacción; las políticas RLS validan el rol y la sesión.

## 4. Lo que ya está hecho

### Limpieza de datos
- Unificados: 4TO ANILLO, ENTEL, 7MO ANILLO (y 7TO), PLAN 3000 (y 3K) en sucursal/operador.

### Panel (`/`)
- Selector de organización, 6 indicadores, gráfico de vencimientos de los próximos 12 meses, barras de estado de crédito y renovación 2026.
- Filtros: búsqueda (cliente, placa, IMEI, documento), vencimiento, crédito, renovación, sucursal, operador.
- Tabla con paginación y orden en el servidor; exportar a CSV (separador `;`, UTF-8 con BOM, protección contra inyección de fórmulas).

### Ficha del equipo/cliente
- Panel lateral al hacer clic en una fila: contacto, equipo GPS, vehículo, contrato, historial mensual (FREMAR), otros equipos del mismo cliente, origen en el Excel.
- Botón de WhatsApp en teléfonos celulares; advertencia en números que parecen de relleno.

### Cobranza (`/cobranza`) — último punto completado (commit 8418c25)
- Cuatro grupos: vencen en 30 días, vencidos hasta 30 días, de 31 a 90, y más de 90. Cada uno con cantidad y monto en Bs.
- Con los datos del 16/11 (ocultando renovados): 87 / 41 / 60 / 382 contratos.
- Botón de WhatsApp por teléfono, con mensaje editable (`{nombre}`, `{vehiculo}`, `{vencimiento}`, guardado en el navegador).
- Buscador, filtro de renovación, interruptor "Ocultar los ya renovados" (activo por defecto), orden por columnas, exportar CSV.
- Los equipos FREMAR no aparecen (no tienen fecha de fin).

### Renovar contrato con historial — implementado localmente
- Botón en la ficha y botón directo en cada fila de cobranza.
- Nuevo vencimiento obligatorio (posterior a hoy en La Paz y al vencimiento actual), año de renovación 2025–2028, responsable y motivo.
- Actualiza la fecha y marca RENOVADO en el año seleccionado. No registra pagos ni cambia el importe o la fecha de inicio.
- Historial visible en la ficha: fecha/hora en La Paz, responsable declarado, motivo, fechas y estados anteriores/nuevos.
- Tabla `radar.historial_renovaciones`, creada en Supabase mediante `radar-backend/migrations/001_historial_renovaciones.sql`; RLS activo y sin permisos para anon/authenticated.
- Guardado transaccional con bloqueo de fila y versión (`xmin`): rechaza fichas desactualizadas con HTTP 409. El contrato y el historial se guardan juntos o se revierten juntos.
- Panel y cobranza se recargan tras guardar. No se renovaron contratos reales durante la implementación.
- Aún no hay login: el nombre del responsable es manual, **no una identidad verificada**. Integrarlo con el usuario autenticado cuando se implemente Auth.
- Los filtros e indicadores existentes siguen mostrando renovación 2026; el formulario permite elegir el año que corresponda.
- Verificación: 8 pruebas unitarias y 1 de integración PostgreSQL con rollback, API HTTP, ESLint, build y apertura/validación del formulario en navegador.
- Pruebas: `cd radar-backend` y `npm test`; integración opcional en PowerShell: `$env:RUN_DB_TESTS='1'; npm test; Remove-Item Env:RUN_DB_TESTS`.
- La migración se aplica antes del backend en otras instalaciones; en este Supabase ya está aplicada. Implementación incluida en el repositorio junto con la migración y las pruebas.

### Login y roles — implementado (pendiente de configurar en cada instalación)
- Inicio de sesión con Supabase Auth (correo y contraseña) a través del backend: `POST /api/auth/login`, `/api/auth/refresh`, `GET /api/auth/me`. Las pantallas y el panel exigen sesión; el token se renueva solo.
- Roles ya definidos en la base (`radar.usuarios`): **admin** (todo y gestión de usuarios), **cobrador** (consulta y renueva) y **lector** (solo consulta). Cuentas desactivadas o sin rol reciben 403.
- El backend se conecta con el rol de base `radar_app` y, en cada petición, fija el usuario de la sesión (`request.jwt.claims`) dentro de la transacción. Así las reglas RLS de la base protegen los datos aunque falle una comprobación del backend.
- Renovar contrato: el responsable ya no se escribe a mano; sale de la sesión (`usuario_id`, correo e `identidad_verificada = true`). Solo admin y cobrador ven el botón.
- Pantalla **Usuarios** (solo admin): cambiar rol o desactivar usando `radar.asignar_acceso`. Las cuentas nuevas se crean y confirman antes en Supabase → Authentication.
- Configuración del backend (`.env`, ver `.env.example`): `DATABASE_URL` con el usuario `radar_app`, `SUPABASE_URL` y `SUPABASE_PUBLISHABLE_KEY`.
- Pruebas: `cd radar-backend` y `npm test` (18 pruebas, incluidas las de sesión y roles).
- La parte de base (roles, funciones, políticas RLS) se creó fuera de las migraciones del repositorio; conviene exportarla a `radar-backend/migrations/` para poder reinstalar.

### Cron diario de estados contractuales — activo en Supabase; código en `main`
- La migración `radar-backend/migrations/002_estados_contrato_diarios.sql` agrega `estado_contrato`, lo inicializa y programa Supabase Cron (`pg_cron`) a las 00:05 de La Paz.
- Los valores son `Sin fecha`, `Vencido`, `Por vencer` (hasta 30 días) y `Vigente`; el mismo estado se recalcula inmediatamente cuando se inserta o cambia `fecha_fin_contrato`.
- Este estado es independiente de pagos, `estado_credito` y `estado_renovacion_*`. No modifica pagos ni fechas de vencimiento.
- La migración ya está aplicada en Supabase. Verificado: pg_cron 1.6.4, job activo a las 04:05 UTC, trigger instalado y 0 filas desactualizadas tras la carga inicial.
- El backend del repositorio ahora lee el estado persistido (`r.estado_contrato`) en panel y cobranza, en vez de recalcularlo dentro de cada consulta.
- El código está publicado en GitHub; falta desplegar la versión nueva del backend en el hosting que se use. No se publicó/deployó ningún servidor durante esta tarea.

### Inventario de equipos con escáner IMEI — código en `main`, permisos aplicados en Supabase
- Nueva pantalla `/inventario`, con búsqueda manual y lectura de códigos por cámara usando ZXing; requiere HTTPS (o localhost) para acceder a la cámara.
- Permite consultar IMEI, crear equipo y editar datos de cliente/equipo/vehículo. Como no existe tabla `clientes`, las sugerencias agrupan datos de clientes existentes en `registros_gps` por documento (o nombre si falta documento).
- Si el IMEI ya aparece, la pantalla presenta los equipos coincidentes y pide confirmación antes de guardar; se permite continuar, según la decisión del usuario.
- Fechas e importe del contrato solo se capturan al crear. La edición no los cambia: las renovaciones deben pasar por la acción que registra historial.
- Las altas y ediciones registran usuario, correo y valores anteriores/nuevos en `radar.historial_equipos`, dentro de la misma transacción que cambia el equipo.
- Se agregó el modo PWA de Quasar, manifiesto/iconos, rutas y llamadas de API autenticadas. El lector puede consultar; admin y cobrador pueden crear y editar.
- Quasar v3 expone variables `QCLI_*` al cliente por defecto. `QCLI_API_URL` configura la API; el valor local por defecto sigue siendo `http://localhost:3000/api`.
- En Supabase ya existían la tabla de auditoría `historial_equipos` y la migración `inventario_alta_edicion_equipos`. Se aplicaron y verificaron permisos RLS/SQL necesarios mediante las migraciones locales `003_inventario_imei.sql` y `004_historial_inventario.sql`; `radar_app` tiene permisos de tabla y secuencias.
- El código está publicado en GitHub `main`; la base de datos está preparada. No se hicieron altas/ediciones de prueba en la base.
- Permisos por columna (migración `005_permisos_por_columna.sql`, aplicada en Supabase el 03/12): `radar_app` ya no tiene INSERT/UPDATE sobre tablas completas. En `registros_gps` solo puede escribir las columnas del inventario y las de Renovar (`fecha_fin_contrato` y `estado_renovacion_*`); estado de crédito, importe, fecha de inicio y estado de contrato quedan bloqueados en la base. En `importaciones` solo puede crear filas y actualizar sus contadores. Verificado en Supabase: no falta ningún permiso que usa el código ni queda ninguno de los prohibidos.
- `002b_historial_equipos.sql` crea la tabla `historial_equipos` (ya existía en Supabase) para poder reinstalar desde cero; es repetible y va antes de la 004.
- Pendiente de exportar a migraciones: el rol `radar_app`, las funciones `rol_actual`/`usuario_actual`/`asignar_acceso`, las tablas `usuarios`/`historial_permisos` y los permisos de `historial_renovaciones`. Hoy solo existen en Supabase.
- Control de versiones y validación de IMEI (03/12): `PUT /api/inventario/equipos/:id` ahora exige `version` (la devuelve `GET /equipos/:id`), responde 409 `conflicto_version` si otra persona editó antes, y solo actualiza (y audita en `historial_equipos`) los campos que llegan y cambiaron; lo omitido ya no se borra. El IMEI se valida con 15 dígitos + dígito de control (Luhn, `services/imei.js` y `utils/imei.js`); en edición solo se exige si el IMEI cambia (los antiguos raros no bloquean). La cámara ignora lecturas inválidas. Tests en `test/inventario.test.js`.
- Prueba manual del usuario: pudo iniciar sesión y abrir dashboard e inventario desde la laptop y el teléfono por la LAN. La cámara se habilitó en `localhost`; por IP local sobre HTTP el navegador del teléfono la bloquea, como se espera. Queda probar el escaneo y altas/ediciones de punta a punta; cámara móvil requiere HTTPS.
- No se ejecutaron las suites de pruebas ni se desplegó el backend/frontend en un hosting durante esta ronda.

### Código compartido
`src/utils/` (`api.js`, `formato.js`, `contacto.js`, `estados.js`) y `src/components/FichaEquipo.vue`.

### API (`/api/dashboard`)
`/`, `/filtros`, `/equipos`, `/equipos.csv`, `/equipos/:id`, `/cobranza`, `/cobranza.csv`, `POST /equipos/:id/renovar`. Consultas parametrizadas y con listas blancas para orden y filtros.

## 5. Supuestos pendientes de confirmar

1. **RENOVADO = ya pagó.** Por eso se ocultan por defecto de la cobranza. Casi todos tienen la fecha de fin vencida, es decir, la fecha no se actualizó al renovar.
2. **"FALTA PAGAR 2"** se pinta en rojo asumiendo que significa dos meses sin pagar. Falta confirmar su significado real.
3. **FREMAR** no tiene lista de cobranza porque no tiene fecha de fin; se cobraría desde su historial mensual.

## 6. Pendientes de datos (esperan decisión tuya)

- Unificar modelo y tipo de vehículo (revisar la vista `radar.revision_modelos`).
- `modelo_gps`: Premium → GPS PREMIUM, INALAMBRICOS → GPS INALAMBRICO.
- Formatos de `mes_registro`.
- Valores basura (`***`, etc.), nombres y placas inconsistentes.
- IMEI duplicados.

## 7. Qué sigue (en orden sugerido)

1. **Acción "Renovar" con historial de cambios: completada.** Ver sección 4. Queda asociar responsable a Supabase Auth cuando exista login y validar con el negocio qué año debe marcar cada renovación.
2. **Cobranza para FREMAR** a partir de `historial_mensual` (FALTA PAGAR / FALTA PAGAR 2), una vez confirmado el significado.
3. **Limpieza de datos pendiente** (sección 6).
4. **Login con Supabase Auth: completado** (ver sección 4). Falta exportar a migraciones la parte de base y crear las cuentas reales del equipo (hoy hay dos cuentas de prueba).
5. **Inventario con escáner de IMEI por cámara: implementado en GitHub `main` y preparado en Supabase.** Falta validar alta/edición con datos de prueba y ofrecer HTTPS si se usará la cámara desde el teléfono.
6. **Pagos por QR** (QR Simple interbancario) con webhook que acredite el pago y renueve el contrato.
7. **Cron diario de estados contractuales: activo en Supabase y código actualizado en GitHub `main`; pendiente desplegar el backend actualizado.**
8. **Despliegue** (backend y frontend) y pruebas finales.

### Respaldo de la estructura de la base (03/12)
- `radar-backend/migrations/000_rol_radar_app_y_acceso.sql` reconstruye el rol `radar_app` (sin contraseña), `usuarios`, `historial_permisos`, `usuario_actual()`, `rol_actual()`, `asignar_acceso()`, permisos y políticas RLS. Es idempotente y se ejecuta antes de `001` y `002b`. Tras correrlo en un proyecto nuevo: `alter role radar_app with password '...'`.
- Aún sin versionar: tablas de cuarentena/archivo/auditoría/respaldo del 19/11 y 02/12, módulo BCP (`bcp_*`, `pagos_confirmados`, `solicitudes_cobro`, `crear_borrador_bcp_anual`) y la estructura base de `registros_gps`, `organizaciones`, `importaciones`, `historial_mensual`. Los datos no se respaldan con migraciones: usar los respaldos de Supabase o `pg_dump`.

### Pruebas por HTTPS con túnel de Cloudflare (10/12)
- `TUNEL_CLOUDFLARE.md` explica cómo abrir la app desde el teléfono con `cloudflared tunnel --url http://localhost:9200` (un solo túnel hacia el frontend). El servidor de desarrollo acepta `*.trycloudflare.com` y reenvía `/api` al backend local; `utils/config.js` usa el mismo origen cuando no se abre desde localhost. Solo para pruebas, no es producción.

