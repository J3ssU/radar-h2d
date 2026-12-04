-- VERIFICACION RLS REAL EN STAGING. Ejecutar con cadena de conexión
-- de usuario PostgreSQL radar_app (NO postgres, NO service_role).
-- El backend RADAR H2D usa radar_app y request.jwt.claims en transacciones.
-- Requiere variables psql --set=admin_id=UUID --set=cobrador_id=UUID --set=lector_id=UUID.
-- SOLAMENTE LECTURA. No cambia datos ni roles. NO ejecutarlo en produccion.
BEGIN READ ONLY;
SELECT set_config('bcp.test.admin',:'admin_id',true);
SELECT set_config('bcp.test.cobrador',:'cobrador_id',true);
SELECT set_config('bcp.test.lector',:'lector_id',true);

DO $$
DECLARE
 v_rol text; v_id uuid; v_n integer; v_c integer;
BEGIN
 FOR v_rol IN SELECT unnest(ARRAY['admin','cobrador','lector','sin_rol']) LOOP
   v_id := CASE v_rol
     WHEN 'admin' THEN current_setting('bcp.test.admin')::uuid
     WHEN 'cobrador' THEN current_setting('bcp.test.cobrador')::uuid
     WHEN 'lector' THEN current_setting('bcp.test.lector')::uuid
     ELSE '00000000-0000-4000-8000-0000000000aa'::uuid END;
   PERFORM set_config('request.jwt.claims',
     jsonb_build_object('sub',v_id::text,'role','authenticated')::text,true);

   IF v_rol='sin_rol' THEN
     IF radar.rol_actual() IS NOT NULL THEN RAISE EXCEPTION 'La cuenta falsa tiene rol'; END IF;
   ELSIF radar.rol_actual() IS DISTINCT FROM v_rol THEN
     RAISE EXCEPTION 'Rol esperado %, obtenido %',v_rol,radar.rol_actual();
   END IF;

   SELECT count(*) INTO v_c FROM radar.cuarentena_demo_20261202 WHERE estado='pendiente';
   SELECT count(*) INTO v_n FROM radar.v_bcp_candidatos_anuales;

   IF v_rol IN ('admin','cobrador') THEN
     IF v_c<>224 OR v_n<>2 THEN
       RAISE EXCEPTION 'RLS bloquea un rol autorizado %, cuarentena % / candidatos %',v_rol,v_c,v_n;
     END IF;
   ELSE
     IF v_c<>0 OR v_n<>0 THEN
       RAISE EXCEPTION 'RLS expone datos a %, cuarentena % / candidatos %',v_rol,v_c,v_n;
     END IF;
   END IF;
 END LOOP;
END $$;
ROLLBACK;
