-- SOLO PARA BASE DE PRUEBAS aislada con cuentas admin + cobrador ACTIVAS.
-- Ejecuta cambios de rol y escrituras transitorias DENTRO de una transaccion
-- que finaliza con ROLLBACK. NO ejecutar esta prueba en PRODUCCION.
-- Requiere rol de migraciones para cambiar radar.usuarios y llamar funciones.
BEGIN;

-- Guarda identidades para probar RLS bajo el mismo rol de conexión de la API.
SELECT set_config('bcp.test.admin_id',(
  SELECT user_id::text FROM radar.usuarios WHERE rol='admin' AND activo ORDER BY user_id LIMIT 1
),true);
SELECT set_config('bcp.test.cobrador_id',(
  SELECT user_id::text FROM radar.usuarios WHERE rol='cobrador' AND activo ORDER BY user_id LIMIT 1
),true);
SELECT set_config('bcp.test.cuarentena_count',(
  SELECT count(*)::text FROM radar.cuarentena_demo_20261202
),true);

DO $test$
DECLARE
  v_admin uuid;
  v_cobrador uuid;
  v_sql text;
  v_resultado text;
  v_registro bigint;
  v_periodo smallint;
BEGIN
  SELECT user_id INTO v_admin FROM radar.usuarios WHERE rol='admin' AND activo ORDER BY user_id LIMIT 1;
  SELECT user_id INTO v_cobrador FROM radar.usuarios WHERE rol='cobrador' AND activo ORDER BY user_id LIMIT 1;
  IF v_admin IS NULL OR v_cobrador IS NULL THEN
    RAISE EXCEPTION 'Sembrar cuentas admin y cobrador en la BASE DE PRUEBAS';
  END IF;

  -- Identidad presente, pero sin fila/rol en radar.usuarios.
  IF EXISTS (
    SELECT 1 FROM radar.usuarios
    WHERE user_id='00000000-0000-4000-8000-0000000000aa'::uuid
  ) THEN RAISE EXCEPTION 'La identidad falsa existe'; END IF;
  PERFORM set_config('request.jwt.claims',
    '{"sub":"00000000-0000-4000-8000-0000000000aa"}',true);
  IF radar.rol_actual() IS NOT NULL THEN RAISE EXCEPTION 'El rol inexistente debe ser NULL'; END IF;
  FOREACH v_sql IN ARRAY ARRAY[
    'SELECT radar.crear_borrador_bcp_anual(1995,2026::smallint)',
    'SELECT radar.personalizar_demo_qr_bcp(''ESTUDIANTE SIN ROL'',''000000000000000'')',
    'SELECT radar.confirmar_manual_demo_qr_bcp(''TEST-SIN-ROL'',true)'
  ] LOOP
    v_resultado:='SIN_ERROR';
    BEGIN EXECUTE v_sql;
    EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_resultado=RETURNED_SQLSTATE; END;
    IF v_resultado<>'42501' THEN
      RAISE EXCEPTION 'Sin rol NO fue rechazado con 42501: %, %',v_sql,v_resultado;
    END IF;
  END LOOP;

  -- Cobrador: puede consultar; no puede confirmar ni modificar demo.
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub',v_cobrador::text)::text,true);
  IF radar.rol_actual() IS DISTINCT FROM 'cobrador' THEN RAISE EXCEPTION 'Cobrador no reconocido'; END IF;
  FOREACH v_sql IN ARRAY ARRAY[
    'SELECT radar.personalizar_demo_qr_bcp(''COBRADOR SIN PERMISO'',''000000000000000'')',
    'SELECT radar.confirmar_manual_demo_qr_bcp(''TEST-COBRADOR'',true)'
  ] LOOP
    v_resultado:='SIN_ERROR';
    BEGIN EXECUTE v_sql;
    EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_resultado=RETURNED_SQLSTATE; END;
    IF v_resultado<>'42501' THEN
      RAISE EXCEPTION 'Cobrador pudo modificar demo: %, %',v_sql,v_resultado;
    END IF;
  END LOOP;

  -- Cobrador autorizado a crear SOLO borrador: prueba reversible.
  SELECT registro_id,periodo INTO v_registro,v_periodo
  FROM radar.v_bcp_candidatos_anuales ORDER BY periodo,registro_id LIMIT 1;
  IF v_registro IS NOT NULL THEN
    PERFORM radar.crear_borrador_bcp_anual(v_registro,v_periodo);
    IF NOT EXISTS (
      SELECT 1 FROM radar.bcp_ordenes_anuales
      WHERE registro_id=v_registro AND periodo=v_periodo
        AND estado='BORRADOR' AND modo='PRUEBAS'
    ) THEN RAISE EXCEPTION 'Borrador autorizado no generado'; END IF;
  ELSE
    RAISE NOTICE 'No hay contratos candidatos en staging; sembrar datos para probar borradores';
  END IF;

  -- Admin: reconocido y con acceso al registro ficticio.
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub',v_admin::text)::text,true);
  IF radar.rol_actual() IS DISTINCT FROM 'admin' THEN RAISE EXCEPTION 'Admin no reconocido'; END IF;
  IF NOT EXISTS (SELECT 1 FROM radar.demo_qr_bcp_universidad
    WHERE codigo='QR-1-BOB-UNIVERSIDAD' AND monto_bs=1) THEN
    RAISE EXCEPTION 'Falta demo Bs 1';
  END IF;
  -- No se ejecuta confirmacion positiva: solo tras verificar realmente BCP.
END $test$;

-- RLS de cuarentena como radar_app para los roles que deben conservar acceso.
SET LOCAL ROLE radar_app;
SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub',current_setting('bcp.test.admin_id'))::text,true);
DO $rls_admin$
BEGIN
  IF current_setting('bcp.test.cuarentena_count')::integer < 1 THEN
    RAISE EXCEPTION 'Sembrar al menos una fila ficticia de cuarentena en staging';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM radar.cuarentena_demo_20261202) THEN
    RAISE EXCEPTION 'Admin no puede leer la cuarentena con RLS';
  END IF;
END $rls_admin$;

SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub',current_setting('bcp.test.cobrador_id'))::text,true);
DO $rls_cobrador$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM radar.cuarentena_demo_20261202) THEN
    RAISE EXCEPTION 'Cobrador no puede leer la cuarentena con RLS';
  END IF;
END $rls_cobrador$;
RESET ROLE;

-- Simular temporalmente rol lector; la transaccion completa se revierte.
UPDATE radar.usuarios SET rol='lector'
WHERE user_id=current_setting('bcp.test.cobrador_id')::uuid;

DO $test$
DECLARE v_id uuid; v_sql text; v_resultado text;
BEGIN
 v_id:=current_setting('bcp.test.cobrador_id')::uuid;
 IF v_id IS NULL THEN RAISE EXCEPTION 'No hay usuario lector para prueba'; END IF;
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',v_id::text)::text,true);
 IF radar.rol_actual() IS DISTINCT FROM 'lector' THEN RAISE EXCEPTION 'Lector no reconocido'; END IF;
 IF EXISTS(SELECT 1 FROM radar.v_bcp_candidatos_anuales) THEN
   RAISE EXCEPTION 'Lector ve candidatos sin autorización';
 END IF;
 FOREACH v_sql IN ARRAY ARRAY[
    'SELECT radar.crear_borrador_bcp_anual(1995,2026::smallint)',
    'SELECT radar.personalizar_demo_qr_bcp(''LECTOR BLOQUEADO'',''000000000000000'')',
    'SELECT radar.confirmar_manual_demo_qr_bcp(''TEST-LECTOR'',true)'
 ] LOOP
   v_resultado:='SIN_ERROR';
   BEGIN EXECUTE v_sql;
   EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_resultado=RETURNED_SQLSTATE; END;
   IF v_resultado<>'42501' THEN RAISE EXCEPTION 'Lector no rechazado: %, %',v_sql,v_resultado; END IF;
 END LOOP;
END $test$;

-- Prueba lector con RLS efectiva como radar_app, no como rol de migraciones.
SET LOCAL ROLE radar_app;
SELECT set_config('request.jwt.claims',
  jsonb_build_object('sub',current_setting('bcp.test.cobrador_id'))::text,true);
DO $rls_lector$
BEGIN
  IF radar.rol_actual() IS DISTINCT FROM 'lector' THEN
    RAISE EXCEPTION 'La identidad de prueba no tiene rol lector';
  END IF;
  IF EXISTS (SELECT 1 FROM radar.cuarentena_demo_20261202) THEN
    RAISE EXCEPTION 'Lector puede leer datos de cuarentena';
  END IF;
END $rls_lector$;
RESET ROLE;

-- Simular temporalmente desactivación de cuenta.
UPDATE radar.usuarios SET activo=false
WHERE user_id=current_setting('bcp.test.cobrador_id')::uuid;

DO $test$
DECLARE v_id uuid; v_sql text; v_resultado text;
BEGIN
 v_id:=current_setting('bcp.test.cobrador_id')::uuid;
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',v_id::text)::text,true);
 IF radar.rol_actual() IS NOT NULL THEN RAISE EXCEPTION 'Cuenta desactivada debe dar rol NULL'; END IF;
 FOREACH v_sql IN ARRAY ARRAY[
    'SELECT radar.crear_borrador_bcp_anual(1995,2026::smallint)',
    'SELECT radar.personalizar_demo_qr_bcp(''DESHABILITADO'',''000000000000000'')',
    'SELECT radar.confirmar_manual_demo_qr_bcp(''TEST-DESHABILITADO'',true)'
 ] LOOP
   v_resultado:='SIN_ERROR';
   BEGIN EXECUTE v_sql;
   EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_resultado=RETURNED_SQLSTATE; END;
   IF v_resultado<>'42501' THEN RAISE EXCEPTION 'Deshabilitado no rechazado: %, %',v_sql,v_resultado; END IF;
 END LOOP;
END $test$;

ROLLBACK; -- restaura usuarios; elimina borradores de la prueba
