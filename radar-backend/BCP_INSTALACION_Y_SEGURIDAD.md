# RADAR H2D — Instalación, seguridad y validación de cobros BCP

## Alcance y situación

Las rutas de `/api/pagos` son **solo cobros anuales RADAR GPS**; FREMAR (Bs 20/Bs 22,50) está EXCLUIDO.
La API bancaria BCP **NO** está integrada: NO se emiten QR con importe ni se
confirman pagos por el banco. El QR personal se carga en el navegador y la
demostración de Bs 1 requiere confirmación **manual** por un administrador.
La prueba usa `radar.demo_qr_bcp_universidad`, aislada de contratos y pagos reales.
No interpretar `estado_renovacion='COBRAR'` como una deuda verificada.

## 1. Migración versionada

`radar-backend/migrations/006_bcp_anualidades_y_demo.sql` crea (si no existen):

- `radar.bcp_configuracion`, `radar.bcp_ordenes_anuales`, `radar.bcp_eventos_pago`;
- `radar.demo_qr_bcp_universidad` (solo 1 registro ficticio de Bs 1);
- `radar.v_bcp_candidatos_anuales` y `radar.v_bcp_panel_anual` con `security_invoker=true`;
- funciones `radar.crear_borrador_bcp_anual`,
  `radar.personalizar_demo_qr_bcp` y `radar.confirmar_manual_demo_qr_bcp`;
- RLS y privilegios restringidos a `radar_app`.

Dependencias: primero aplicar en orden las migraciones 000 a 005 del proyecto y
tener `radar.registros_gps` / `radar.organizaciones` preparadas. La
tabla `radar.cuarentena_demo_20261202` se define si falta, **pero los 224
registros originales de cuarentena no se recrean a partir del esquema**.
Antes de habilitar borradores en otro ambiente hay que reconciliar registros
excluidos, contratos `COBRAR` y su historial. Un ambiente vacío no está
listo para cobrar por tener solo las tablas.

### Procedimiento

1. Tomar un respaldo y utilizar **primero un proyecto Supabase de pruebas separado**.
   A fecha de esta revisión, **NO se ha verificado esta migración en una
   base de pruebas independiente**.
2. Cargar un entorno de prueba que contenga esquema base, datos ficticios y
   roles/usuarios de prueba; aplicar 000-005 en el orden previsto.
3. En `radar-backend`, aplicar 006 con un cliente `psql` y una conexión de
   migración configurada **fuera del repositorio**:

   ```powershell
   # En PowerShell, desde radar-backend; variable de entorno configurada privadamente.
   psql "$env:MIGRATION_DATABASE_URL" -X -v ON_ERROR_STOP=1 -f ".\migrations\006_bcp_anualidades_y_demo.sql"
   ```

4. Ejecutar `psql "$env:MIGRATION_DATABASE_URL" -X -v ON_ERROR_STOP=1 -f ".\verificaciones\verificar_bcp.sql"`
   y `npm.cmd test`. Ejecutar también en **BASE DE PRUEBAS exclusivamente**:
   `psql "$env:MIGRATION_DATABASE_URL" -X -v ON_ERROR_STOP=1 -f ".\verificaciones\test_bcp_roles_staging.sql"`.
   Ese script ensaya admin/cobrador/lector, sin rol y cuenta deshabilitada,
   altera permisos solo transitoriamente y finaliza con ROLLBACK.
   **NUNCA ejecutarlo en producción**. Validar también las sesiones
   reales en la API y el navegador. Si falta `psql`, instalar
   cliente PostgreSQL; no ejecutar SQL como usuario `radar_app`.
5. No promover la migración a producción hasta aprobar las verificaciones
   de entorno. En producción, revisar `supabase_migrations.schema_migrations`
   o el sistema de migraciones usado por el equipo para evitar volver a
   registrar una versión ya aplicada manualmente. **No ejecutar migraciones
   antiguas indiscriminadamente sobre la base existente**.

### Criterios para aceptar

- `GET /api/pagos/estado` devuelve `pagos_reales_habilitados:false`.
- `admin` y `cobrador` pueden consultar candidatos y órdenes; `lector`
  recibe 403 de la API y la vista de candidatos devuelve 0 filas.
- `BCP_BORRADORES_HABILITADOS=false` rechaza POST /borradores sin tocar BD.
- En **base de pruebas** con `true`, un candidato no bloqueado genera un
  registro `BORRADOR` con importe del contrato; no `PAGADO` ni QR.
- No se crean borradores para FREMAR, clientes en cuarentena o períodos sin `COBRAR`.
- `cobrador` no puede confirmar la demo Bs 1; `admin` solo confirma
  tras validar **personalmente** la referencia en la banca. No usar una
  referencia inventada como evidencia de pago.
- La confirmación de la demo actualiza **solo** `demo_qr_bcp_universidad`.
  No toca `registros_gps`, `historial_renovaciones`, `pagos_confirmados`
  ni `bcp_ordenes_anuales`.

## 2. Interruptor de escritura

`radar-backend/.env.example` incluye:

```text
BCP_BORRADORES_HABILITADOS=false
```

Por defecto, el backend rechaza `POST /api/pagos/borradores` con 403.
Cuando se habilita explícitamente, **solo** crea `BORRADOR`; el monto
se lee en PostgreSQL y no viene del cliente. No poner este valor en
`radar-frontend/.env`. La demo de Bs 1 es **un flujo separado**: la
confirmación manual está protegida por el rol `admin` y el cliente
debe verificar la transferencia en BCP antes de usarla.
No hay ningún endpoint para confirmar cobros reales mediante API BCP.

## 3. Seguridad, deuda técnica y medidas obligatorias

- Rotar contraseñas expuestas de `radar_app` y del usuario de migración;
  actualizar `.env` de todas las computadoras que las usen. **No subirlas
  a GitHub, capturas, logs ni chats**.
- El backend usa conexión `radar_app` con RLS y delega identidad mediante
  `request.jwt.claims` en transacciones. Es **crítico** mantener
  `DATABASE_URL` inaccesible desde el navegador; quien obtenga esa
  contraseña podría suplantar usuarios en la base al fijar esos claims.
  Para producción, migrar a autenticación verificable en el servidor/BD,
  no confiar en un JWT que el cliente SQL puede establecer a voluntad.
- `SECURITY DEFINER` no verifica directamente una firma bancaria: las
  funciones de demo solo registran que un administrador declaró haber
  validado la transferencia en su banca. Las tres funciones deben rechazar
  los roles `NULL` expresamente mediante `IS DISTINCT FROM` o `IS NULL` antes
  de efectuar cambios.
- La migración usa `security_invoker=true`, revoca `anon` y
  `authenticated`, restringe EXECUTE a `radar_app` y fija
  `search_path=''` en las funciones elevadas. La vista de candidatos
  exige además `rol_actual() IN ('admin','cobrador')`.
- Los roles `admin`/`cobrador`/`lector` son **roles de la aplicación**
  guardados en `radar.usuarios`: comparten el login PostgreSQL
  `radar_app`; comprobar ambos niveles de acceso.
- No publicar la PWA local como si fuera una pasarela bancaria en producción.
  Falta contrato BCP, API de generación y conciliación, validación de
  firma de callbacks, referencias idempotentes y monitoreo.

## 4. Pruebas útiles

En `radar-backend`:

```powershell
npm.cmd test
```

El archivo `verificar_bcp.sql` es de **solo lectura** y verifica
privilegios, RLS, funciones, vistas y controles de base, sin enviar dinero.
Los tests Node de rutas usan **mocks**, por lo que pasar 45 pruebas
unitarias no equivale a una integración bancaria real ni a validar una
base de prueba separada.

**Estado de esta revisión**: migración 006 creada en rama de desarrollo.
El parche del rol NULL ya está aplicado en Supabase real y una cuenta sin rol
obtuvo rechazo 42501 en las tres funciones. El esquema está documentado,
y parche de guardias contra rol NULL aplicado a Supabase real y verificado
con una identidad sin rol;
comparada con objetos existentes de Supabase y ejecutada allí en una
transacción que terminó en `ROLLBACK` (sin persistir cambios). Los
pasos en base de prueba independiente y pruebas extremo-a-extremo
siguen pendientes.
