-- SOLO STAGING con seed_bcp_ficticio.sql. Prueba configuración dinámica,
-- no hay confirmación bancaria, todo se deshace con ROLLBACK.
BEGIN;
DO $guard$
BEGIN
 IF (SELECT count(*) FROM radar.cuarentena_demo_20261202 WHERE estado='pendiente')<>224 OR
    EXISTS(SELECT 1 FROM radar.cuarentena_demo_20261202
           WHERE coalesce(registro_original->>'staging','false')<>'true') THEN
   RAISE EXCEPTION 'El entorno no parece staging sintético';
 END IF;
 IF (SELECT count(*) FROM radar.registros_gps) <> 232 THEN
   RAISE EXCEPTION 'El staging contiene un número inesperado de GPS ficticios';
 END IF;
END $guard$;

DO $test$
DECLARE v_admin uuid; v_n integer; v_registro bigint; v_codigo text;
BEGIN
 SELECT user_id INTO v_admin FROM radar.usuarios WHERE activo AND rol='admin' LIMIT 1;
 IF v_admin IS NULL THEN RAISE EXCEPTION 'No hay cuenta de prueba admin'; END IF;
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',v_admin::text)::text,true);

 -- Organización 30, máximo Bs5000 y períodos 2026/2027 => exactamente dos.
 SELECT count(*) INTO v_n FROM radar.v_bcp_candidatos_anuales;
 IF v_n<>2 THEN RAISE EXCEPTION 'Se esperaban 2 candidatos; aparecieron %',v_n; END IF;

 -- Ampliar max y años debería mostrar 4 contratos elegibles sintéticos.
 UPDATE radar.bcp_configuracion
 SET monto_maximo_bs=10000,periodos_habilitados=ARRAY[2026,2027,2028]::smallint[]
 WHERE clave='RADAR_H2D_ANUAL';
 SELECT count(*) INTO v_n FROM radar.v_bcp_candidatos_anuales;
 IF v_n<>4 THEN RAISE EXCEPTION 'Configuración dinámica falló: esperados 4, hay %',v_n; END IF;

 -- FREMAR NUNCA genera candidatos ni borradores; incluso si se cambia
 -- manualmente la configuración de la organización.
 UPDATE radar.bcp_configuracion SET organizacion_id=10 WHERE clave='RADAR_H2D_ANUAL';
 SELECT count(*) INTO v_n FROM radar.v_bcp_candidatos_anuales;
 IF v_n<>0 THEN RAISE EXCEPTION 'Grave: FREMAR está expuesta al QR anual'; END IF;
 SELECT id INTO v_registro FROM radar.registros_gps WHERE organizacion_id=10 LIMIT 1;
 v_codigo:='SIN_ERROR';
 BEGIN PERFORM radar.crear_borrador_bcp_anual(v_registro,2026::smallint);
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS v_codigo=RETURNED_SQLSTATE; END;
 IF v_codigo<>'22023' THEN
   RAISE EXCEPTION 'FREMAR no bloqueada por la función; SQLSTATE %',v_codigo;
 END IF;

 -- Al cambiar a Pedidos Ya solamente su contrato ficticio es candidato.
 UPDATE radar.bcp_configuracion SET organizacion_id=20 WHERE clave='RADAR_H2D_ANUAL';
 SELECT count(*) INTO v_n FROM radar.v_bcp_candidatos_anuales;
 IF v_n<>1 THEN RAISE EXCEPTION 'Organización configurable no aplicada: %',v_n; END IF;
END $test$;
ROLLBACK;
