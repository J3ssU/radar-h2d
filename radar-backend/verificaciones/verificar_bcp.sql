-- Verificacion de seguridad BCP: SOLO LECTURA. No genera pagos ni borradores.
-- Usar psql ... -v ON_ERROR_STOP=1 -f radar-backend/verificaciones/verificar_bcp.sql
BEGIN READ ONLY;

DO $$
DECLARE
  t text;
  f text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'radar.bcp_configuracion','radar.bcp_ordenes_anuales',
    'radar.bcp_eventos_pago','radar.demo_qr_bcp_universidad',
    'radar.cuarentena_demo_20261202'
  ] LOOP
    IF to_regclass(t) IS NULL THEN
      RAISE EXCEPTION 'Falta tabla %',t;
    END IF;
    IF NOT (SELECT c.relrowsecurity FROM pg_class c WHERE c.oid=to_regclass(t)) THEN
      RAISE EXCEPTION 'Falta RLS en %',t;
    END IF;
  END LOOP;

  FOREACH t IN ARRAY ARRAY[
    'radar.v_bcp_candidatos_anuales','radar.v_bcp_panel_anual'
  ] LOOP
    IF to_regclass(t) IS NULL THEN
      RAISE EXCEPTION 'Falta vista %',t;
    END IF;
    IF NOT EXISTS(
      SELECT 1 FROM pg_class c,
        LATERAL pg_options_to_table(c.reloptions) op
      WHERE c.oid=to_regclass(t)
        AND op.option_name='security_invoker' AND op.option_value='true'
    ) THEN
      RAISE EXCEPTION 'Vista sin security_invoker=true: %',t;
    END IF;
    IF has_table_privilege('anon',t,'SELECT') OR
       has_table_privilege('authenticated',t,'SELECT') THEN
      RAISE EXCEPTION 'Vista expuesta a anon/authenticated: %',t;
    END IF;
  END LOOP;

  FOREACH t IN ARRAY ARRAY[
    'radar.bcp_configuracion','radar.bcp_ordenes_anuales',
    'radar.bcp_eventos_pago','radar.demo_qr_bcp_universidad'
  ] LOOP
    IF has_table_privilege('anon',t,'SELECT') OR
       has_table_privilege('anon',t,'UPDATE') OR
       has_table_privilege('authenticated',t,'SELECT') OR
       has_table_privilege('authenticated',t,'UPDATE') OR
       has_table_privilege('radar_app',t,'UPDATE') OR
       has_table_privilege('radar_app',t,'DELETE') OR
       has_table_privilege('radar_app',t,'INSERT') THEN
      RAISE EXCEPTION 'Privilegio de tabla demasiado amplio: %',t;
    END IF;
  END LOOP;

  IF NOT has_table_privilege('radar_app','radar.bcp_ordenes_anuales','SELECT')
     OR NOT has_table_privilege('radar_app','radar.demo_qr_bcp_universidad','SELECT')
     OR NOT has_table_privilege('radar_app','radar.v_bcp_candidatos_anuales','SELECT') THEN
     RAISE EXCEPTION 'Faltan permisos internos de lectura';
  END IF;

  FOREACH f IN ARRAY ARRAY[
    'radar.crear_borrador_bcp_anual(bigint,smallint)',
    'radar.personalizar_demo_qr_bcp(text,text)',
    'radar.confirmar_manual_demo_qr_bcp(text,boolean)'
  ] LOOP
    IF to_regprocedure(f) IS NULL THEN
      RAISE EXCEPTION 'Falta funcion %',f;
    END IF;
    IF has_function_privilege('anon',f,'EXECUTE') OR
       has_function_privilege('authenticated',f,'EXECUTE') OR
       NOT has_function_privilege('radar_app',f,'EXECUTE') THEN
      RAISE EXCEPTION 'Permisos EXECUTE incorrectos en %',f;
    END IF;
    IF NOT EXISTS(
      SELECT 1 FROM pg_proc p
      WHERE p.oid=to_regprocedure(f) AND p.prosecdef
        AND p.proconfig @> ARRAY['search_path=""']::text[]
    ) THEN
      RAISE EXCEPTION 'SECURITY DEFINER/search_path incorrecto en %',f;
    END IF;
  END LOOP;

  IF NOT EXISTS(
    SELECT 1 FROM pg_policies
    WHERE schemaname='radar' AND tablename='bcp_ordenes_anuales'
      AND policyname='bcp_ordenes_solo_personal' AND cmd='SELECT'
  ) THEN RAISE EXCEPTION 'Falta politica de lectura de ordenes'; END IF;

  IF NOT EXISTS(
    SELECT 1 FROM pg_policies
    WHERE schemaname='radar' AND tablename='demo_qr_bcp_universidad'
      AND policyname='demo_qr_bcp_ver_personal' AND cmd='SELECT'
  ) THEN RAISE EXCEPTION 'Falta politica de lectura de demo'; END IF;

  IF NOT EXISTS(
    SELECT 1 FROM pg_policies
    WHERE schemaname='radar' AND tablename='cuarentena_demo_20261202'
      AND policyname='lectura_cuarentena_operativa' AND cmd='SELECT'
      AND roles=ARRAY['radar_app']::name[]
      AND position('admin' in lower(qual))>0
      AND position('cobrador' in lower(qual))>0
      AND position('lector' in lower(qual))=0
  ) THEN RAISE EXCEPTION 'La cuarentena no esta limitada a admin/cobrador'; END IF;

  IF NOT EXISTS(
    SELECT 1 FROM radar.bcp_configuracion
    WHERE clave='RADAR_H2D_ANUAL' AND modo='PRUEBAS'
      AND NOT pagos_reales_habilitados AND NOT banco_autorizado
  ) THEN RAISE EXCEPTION 'BCP no esta en modo seguro de pruebas'; END IF;

  IF NOT EXISTS(
    SELECT 1 FROM radar.demo_qr_bcp_universidad
    WHERE codigo='QR-1-BOB-UNIVERSIDAD' AND monto_bs=1 AND moneda='BOB'
  ) THEN RAISE EXCEPTION 'Demo Bs 1 no coincide con especificacion'; END IF;

  IF EXISTS(
    SELECT 1 FROM radar.v_bcp_candidatos_anuales
    WHERE organizacion_id<>3 OR monto_anual_bs<=0 OR monto_anual_bs>100000
  ) THEN RAISE EXCEPTION 'La vista incluye candidatos fuera del criterio anual'; END IF;

  IF EXISTS(
    SELECT 1 FROM radar.v_bcp_candidatos_anuales v
    JOIN radar.cuarentena_demo_20261202 c ON c.registro_id=v.registro_id
    WHERE c.estado='pendiente'
  ) THEN RAISE EXCEPTION 'La vista incluye registros en cuarentena'; END IF;

  RAISE NOTICE 'OK: estructura BCP, RLS, vistas invoker, permisos y controles de prueba';
END;
$$;
ROLLBACK;
