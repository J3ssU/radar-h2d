-- EXCLUSIVAMENTE staging con datos sintéticos y usuarios admin/cobrador/lector.
-- No requiere SET ROLE radar_app. Verificaciones RLS reales: ver test_bcp_rls_radar_app.sql
-- No confirma pagos. Modifica temporalmente la cuenta lector y crea un borrador,
-- luego deshace TODO con ROLLBACK.
BEGIN;

DO $guard$
BEGIN
 IF (SELECT count(*) FROM radar.cuarentena_demo_20261202 WHERE estado='pendiente')<>224 OR
    EXISTS (SELECT 1 FROM radar.cuarentena_demo_20261202
            WHERE coalesce(registro_original->>'staging','false')<>'true') THEN
   RAISE EXCEPTION 'Entorno no es staging sintético: 224 registros pendientes requeridos';
 END IF;
 IF (SELECT count(*) FROM radar.usuarios WHERE rol='admin' AND activo)<1 OR
    (SELECT count(*) FROM radar.usuarios WHERE rol='cobrador' AND activo)<1 OR
    (SELECT count(*) FROM radar.usuarios WHERE rol='lector' AND activo)<1 THEN
   RAISE EXCEPTION 'Crear 3 usuarios staging (admin,cobrador,lector) antes de esta prueba';
 END IF;
END $guard$;

DO $checks$
DECLARE
  v_admin uuid;
  v_cobrador uuid;
  v_lector uuid;
  v_sin_rol uuid := '00000000-0000-4000-8000-0000000000aa'::uuid;
  v_sql text; v_codigo text;
  v_registro bigint; v_periodo smallint;
  v_n_antes integer;
BEGIN
  SELECT user_id INTO v_admin FROM radar.usuarios WHERE rol='admin' AND activo LIMIT 1;
  SELECT user_id INTO v_cobrador FROM radar.usuarios WHERE rol='cobrador' AND activo LIMIT 1;
  SELECT user_id INTO v_lector FROM radar.usuarios WHERE rol='lector' AND activo LIMIT 1;

  -- Ningún rol o cuenta sin alta: debe denegar 3 funciones con 42501.
  IF EXISTS(SELECT 1 FROM radar.usuarios WHERE user_id=v_sin_rol) THEN
   RAISE EXCEPTION 'UUID sin rol ya se usa; modificar test';
  END IF;
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',v_sin_rol::text)::text,true);
  IF radar.rol_actual() IS NOT NULL THEN RAISE EXCEPTION 'Debe resultar rol NULL'; END IF;
  FOREACH v_sql IN ARRAY ARRAY[
    'SELECT radar.crear_borrador_bcp_anual(9001,2026::smallint)',
    'SELECT radar.personalizar_demo_qr_bcp(''SIN ROL'',''000000000000000'')',
    'SELECT radar.confirmar_manual_demo_qr_bcp(''REF-SIN-ROL'',true)'
  ] LOOP
    v_codigo:='SIN_ERROR';
    BEGIN EXECUTE v_sql; EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_codigo=RETURNED_SQLSTATE; END;
    IF v_codigo<>'42501' THEN RAISE EXCEPTION 'NULL no bloqueado: %: %',v_sql,v_codigo; END IF;
  END LOOP;

  -- Cobrador: no puede confirmar ni modificar demo; sí crear borrador de staging.
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',v_cobrador::text)::text,true);
  IF radar.rol_actual() IS DISTINCT FROM 'cobrador' THEN RAISE EXCEPTION 'Rol cobrador inválido'; END IF;
  FOREACH v_sql IN ARRAY ARRAY[
    'SELECT radar.personalizar_demo_qr_bcp(''COBRADOR'',''000000000000000'')',
    'SELECT radar.confirmar_manual_demo_qr_bcp(''REF-COBRADOR'',true)'
  ] LOOP
    v_codigo:='SIN_ERROR';
    BEGIN EXECUTE v_sql; EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_codigo=RETURNED_SQLSTATE; END;
    IF v_codigo<>'42501' THEN RAISE EXCEPTION 'Cobrador no bloqueado: %: %',v_sql,v_codigo; END IF;
  END LOOP;
  SELECT registro_id,periodo INTO v_registro,v_periodo
  FROM radar.v_bcp_candidatos_anuales
  WHERE monto_anual_bs=350 AND periodo=2026 LIMIT 1;
  IF v_registro IS NULL THEN RAISE EXCEPTION 'Falta contrato sintético elegible de Bs 350'; END IF;
  SELECT count(*) INTO v_n_antes FROM radar.bcp_ordenes_anuales;
  PERFORM radar.crear_borrador_bcp_anual(v_registro,v_periodo);
  IF (SELECT count(*) FROM radar.bcp_ordenes_anuales) <> v_n_antes+1 OR
     NOT EXISTS(SELECT 1 FROM radar.bcp_ordenes_anuales
                WHERE registro_id=v_registro AND estado='BORRADOR' AND modo='PRUEBAS' AND monto_bs=350) THEN
    RAISE EXCEPTION 'Borrador staging incorrecto';
  END IF;

  -- Lector: las 3 funciones denegadas.
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',v_lector::text)::text,true);
  IF radar.rol_actual() IS DISTINCT FROM 'lector' THEN RAISE EXCEPTION 'Rol lector inválido'; END IF;
  FOREACH v_sql IN ARRAY ARRAY[
    'SELECT radar.crear_borrador_bcp_anual(9001,2026::smallint)',
    'SELECT radar.personalizar_demo_qr_bcp(''LECTOR'',''000000000000000'')',
    'SELECT radar.confirmar_manual_demo_qr_bcp(''REF-LECTOR'',true)'
  ] LOOP
    v_codigo:='SIN_ERROR';
    BEGIN EXECUTE v_sql; EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_codigo=RETURNED_SQLSTATE; END;
    IF v_codigo<>'42501' THEN RAISE EXCEPTION 'Lector no bloqueado: %: %',v_sql,v_codigo; END IF;
  END LOOP;

  -- Cuenta deshabilitada: sin rol. No deja el cambio persistido.
  UPDATE radar.usuarios SET activo=false WHERE user_id=v_lector;
  IF radar.rol_actual() IS NOT NULL THEN RAISE EXCEPTION 'Cuenta inactiva tiene rol'; END IF;
  FOREACH v_sql IN ARRAY ARRAY[
    'SELECT radar.crear_borrador_bcp_anual(9001,2026::smallint)',
    'SELECT radar.personalizar_demo_qr_bcp(''INACTIVO'',''000000000000000'')',
    'SELECT radar.confirmar_manual_demo_qr_bcp(''REF-INACTIVO'',true)'
  ] LOOP
    v_codigo:='SIN_ERROR';
    BEGIN EXECUTE v_sql; EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_codigo=RETURNED_SQLSTATE; END;
    IF v_codigo<>'42501' THEN RAISE EXCEPTION 'Inactivo no bloqueado: %: %',v_sql,v_codigo; END IF;
  END LOOP;

  -- Admin autorizado; esta prueba NUNCA finge haber recibido Bs 1 del banco.
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',v_admin::text)::text,true);
  IF radar.rol_actual() IS DISTINCT FROM 'admin' THEN RAISE EXCEPTION 'Admin no autorizado'; END IF;
  IF NOT EXISTS(SELECT 1 FROM radar.demo_qr_bcp_universidad
                WHERE codigo='QR-1-BOB-UNIVERSIDAD' AND monto_bs=1) THEN
    RAISE EXCEPTION 'Falta demostración ficticia';
  END IF;
END $checks$;
ROLLBACK;
