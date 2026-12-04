-- Ejecutar SOLO EN STAGING con cuentas de Supabase Authentication
-- creadas y confirmadas previamente en el panel Auth.
-- Correo de ejemplo: admin-staging@radar.example, cobrador-staging@radar.example,
-- lector-staging@radar.example. NO usar estas direcciones en el sistema real.
BEGIN;
DO $guard$
BEGIN
 IF (SELECT count(*) FROM radar.cuarentena_demo_20261202 WHERE estado='pendiente')<>224 OR
    EXISTS (SELECT 1 FROM radar.cuarentena_demo_20261202
            WHERE coalesce(registro_original->>'staging','false')<>'true') THEN
  RAISE EXCEPTION 'No es el staging preparado con datos ficticios: se cancela';
 END IF;
 IF (SELECT count(*) FROM auth.users
   WHERE email IN('admin-staging@radar.example',
                  'cobrador-staging@radar.example',
                  'lector-staging@radar.example'))<>3 THEN
  RAISE EXCEPTION 'Crear tres usuarios Auth de prueba, aun faltan';
 END IF;
END $guard$;

INSERT INTO radar.usuarios(user_id,email,rol,activo)
SELECT id,lower(email),
 CASE lower(email)
   WHEN 'admin-staging@radar.example' THEN 'admin'
   WHEN 'cobrador-staging@radar.example' THEN 'cobrador'
   WHEN 'lector-staging@radar.example' THEN 'lector'
 END, true
FROM auth.users
WHERE lower(email) IN('admin-staging@radar.example',
                      'cobrador-staging@radar.example',
                      'lector-staging@radar.example')
ON CONFLICT(user_id) DO UPDATE SET
 email=EXCLUDED.email,rol=EXCLUDED.rol,activo=true,actualizado_en=now();

DO $check$
BEGIN
 IF (SELECT count(DISTINCT rol) FROM radar.usuarios WHERE activo
 AND email IN('admin-staging@radar.example',
              'cobrador-staging@radar.example',
              'lector-staging@radar.example'))<>3 THEN
   RAISE EXCEPTION 'No se pudo asignar los tres roles de prueba';
 END IF;
END $check$;
COMMIT;
