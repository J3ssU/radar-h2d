-- 008 | BCP: configuracion centralizada (sin IDs ni limites incrustados).
-- Requiere 000-007 y datos importados. Seguro si se ejecuta de nuevo.
-- Los pagos reales siguen INACTIVOS y el interruptor de borradores permanece en el backend.
BEGIN;

ALTER TABLE radar.bcp_configuracion
 ADD COLUMN IF NOT EXISTS organizacion_id smallint REFERENCES radar.organizaciones(id),
 ADD COLUMN IF NOT EXISTS monto_maximo_bs numeric(12,2) NOT NULL DEFAULT 100000.00,
 ADD COLUMN IF NOT EXISTS periodos_habilitados smallint[] NOT NULL DEFAULT ARRAY[2026,2027]::smallint[];

DO $$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint
                WHERE conrelid='radar.bcp_configuracion'::regclass AND conname='bcp_cfg_monto_positivo') THEN
   ALTER TABLE radar.bcp_configuracion
    ADD CONSTRAINT bcp_cfg_monto_positivo CHECK(monto_maximo_bs > 0);
 END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_constraint
                WHERE conrelid='radar.bcp_configuracion'::regclass AND conname='bcp_cfg_periodos_validos') THEN
   ALTER TABLE radar.bcp_configuracion
    ADD CONSTRAINT bcp_cfg_periodos_validos CHECK(
      cardinality(periodos_habilitados) BETWEEN 1 AND 4
      AND periodos_habilitados <@ ARRAY[2025,2026,2027,2028]::smallint[]
      AND array_position(periodos_habilitados,NULL) IS NULL
    );
 END IF;
END $$;

-- En el proyecto existente resolvemos la organizacion POR NOMBRE, nunca por ID 3.
-- En staging vacio permanecera NULL hasta sembrar datos y configurar el entorno.
UPDATE radar.bcp_configuracion c
   SET organizacion_id = (SELECT o.id FROM radar.organizaciones o
                         WHERE upper(btrim(o.nombre))='RADAR GPS'
                         ORDER BY o.id LIMIT 1),
       actualizado_en = now()
 WHERE c.clave='RADAR_H2D_ANUAL' AND c.organizacion_id IS NULL
   AND EXISTS (SELECT 1 FROM radar.organizaciones o WHERE upper(btrim(o.nombre))='RADAR GPS');

-- Configuracion no contiene secretos bancarios; solo admin/cobrador pueden leerla.
ALTER TABLE radar.bcp_configuracion ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON radar.bcp_configuracion FROM PUBLIC,anon,authenticated,radar_app;
GRANT SELECT ON radar.bcp_configuracion TO radar_app;
DO $$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_policies
   WHERE schemaname='radar' AND tablename='bcp_configuracion'
     AND policyname='bcp_cfg_solo_personal') THEN
   CREATE POLICY bcp_cfg_solo_personal ON radar.bcp_configuracion
     FOR SELECT TO radar_app
     USING ((SELECT radar.rol_actual()) IN ('admin','cobrador'));
 END IF;
END $$;

-- A partir de ahora tambien el selector de candidatos depende de la configuracion
-- de la BCP. La vista es invoker y las tablas fuente aplican RLS al rol radar_app.
CREATE OR REPLACE VIEW radar.v_bcp_candidatos_anuales
WITH (security_invoker=true) AS
SELECT r.id AS registro_id, r.organizacion_id, r.nombre_cliente, r.imei,
       r.fecha_fin_contrato, r.estado_contrato, p.periodo,
       p.estado_renovacion AS estado_renovacion_original,
       r.importe_contrato::numeric(12,2) AS monto_anual_bs,
       'BOB'::text AS moneda, 'PENDIENTE_REVISION_Y_APROBACION'::text AS preparacion
FROM radar.bcp_configuracion cfg
JOIN radar.registros_gps r ON r.organizacion_id=cfg.organizacion_id
JOIN radar.organizaciones org ON org.id=r.organizacion_id
CROSS JOIN LATERAL(
  VALUES (2025::smallint,r.estado_renovacion_2025),
         (2026::smallint,r.estado_renovacion_2026),
         (2027::smallint,r.estado_renovacion_2027),
         (2028::smallint,r.estado_renovacion_2028)
) p(periodo,estado_renovacion)
WHERE cfg.clave='RADAR_H2D_ANUAL'
  AND cfg.organizacion_id IS NOT NULL
  AND upper(btrim(org.nombre)) <> 'FREMAR'
  AND (SELECT radar.rol_actual()) IN ('admin','cobrador')
  AND p.periodo=ANY(cfg.periodos_habilitados)
  AND r.importe_contrato>0 AND r.importe_contrato<=cfg.monto_maximo_bs
  AND upper(btrim(p.estado_renovacion))='COBRAR'
  AND NOT EXISTS (SELECT 1 FROM radar.cuarentena_demo_20261202 q
                  WHERE q.registro_id=r.id AND q.estado='pendiente')
  AND NOT EXISTS (SELECT 1 FROM radar.bcp_ordenes_anuales o
                  WHERE o.registro_id=r.id AND o.periodo=p.periodo
                    AND o.estado NOT IN ('CANCELADO','RECHAZADO','EXPIRADO'));

REVOKE ALL ON radar.v_bcp_candidatos_anuales FROM PUBLIC,anon,authenticated;
GRANT SELECT ON radar.v_bcp_candidatos_anuales TO radar_app;

-- Solo personal con rol exacto, no NULL. Configuracion e importe se leen en SQL,
-- no se aceptan importes u organizaciones proporcionados por el navegador.
CREATE OR REPLACE FUNCTION radar.crear_borrador_bcp_anual(
 p_registro_id bigint,p_periodo smallint
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
 v_usuario uuid; v_rol text; v_r radar.registros_gps%ROWTYPE;
 v_cfg radar.bcp_configuracion%ROWTYPE; v_flag text; v_orden uuid;
BEGIN
 v_usuario:=radar.usuario_actual(); v_rol:=radar.rol_actual();
 IF v_usuario IS NULL OR v_rol IS NULL OR v_rol NOT IN ('admin','cobrador') THEN
   RAISE EXCEPTION 'Acceso no autorizado' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_cfg FROM radar.bcp_configuracion
 WHERE clave='RADAR_H2D_ANUAL' FOR SHARE;
 IF NOT FOUND OR v_cfg.organizacion_id IS NULL THEN
    RAISE EXCEPTION 'BCP sin organizacion configurada' USING ERRCODE='22023';
 END IF;
 -- FREMAR factura recargas de Bs 20/22,50. Nunca habilitar QR anual aquí,
 -- aunque alguien cambie la organización de la configuración por error.
 IF EXISTS(SELECT 1 FROM radar.organizaciones o
           WHERE o.id=v_cfg.organizacion_id AND upper(btrim(o.nombre))='FREMAR') THEN
    RAISE EXCEPTION 'Los importes FREMAR se facturan; QR anual prohibido'
      USING ERRCODE='22023';
 END IF;
 IF p_periodo IS NULL OR NOT(p_periodo=ANY(v_cfg.periodos_habilitados)) THEN
    RAISE EXCEPTION 'Periodo anual no habilitado' USING ERRCODE='22023';
 END IF;
 SELECT * INTO v_r FROM radar.registros_gps
 WHERE id=p_registro_id AND organizacion_id=v_cfg.organizacion_id FOR SHARE;
 IF NOT FOUND OR v_r.importe_contrato IS NULL OR
    v_r.importe_contrato<=0 OR v_r.importe_contrato>v_cfg.monto_maximo_bs THEN
    RAISE EXCEPTION 'Registro anual no elegible' USING ERRCODE='22023';
 END IF;
 IF EXISTS (SELECT 1 FROM radar.cuarentena_demo_20261202 q
            WHERE q.registro_id=v_r.id AND q.estado='pendiente') THEN
    RAISE EXCEPTION 'Registro apartado para validar' USING ERRCODE='22023';
 END IF;
 v_flag:=CASE p_periodo
            WHEN 2025 THEN v_r.estado_renovacion_2025
            WHEN 2026 THEN v_r.estado_renovacion_2026
            WHEN 2027 THEN v_r.estado_renovacion_2027
            WHEN 2028 THEN v_r.estado_renovacion_2028
         END;
 IF upper(btrim(coalesce(v_flag,'')))<>'COBRAR' THEN
    RAISE EXCEPTION 'Sin indicacion COBRAR' USING ERRCODE='22023';
 END IF;
 INSERT INTO radar.bcp_ordenes_anuales
 (registro_id,periodo,monto_bs,moneda,modo,estado,creado_por)
 VALUES(v_r.id,p_periodo,v_r.importe_contrato,'BOB','PRUEBAS','BORRADOR',v_usuario)
 RETURNING id INTO v_orden;
 INSERT INTO radar.bcp_eventos_pago(orden_id,tipo,detalle)
 VALUES(v_orden,'SOLICITUD',jsonb_build_object('tipo','borrador_interno',
       'modo','PRUEBAS','creado_por',v_usuario::text));
 RETURN v_orden;
END;
$$;
REVOKE ALL ON FUNCTION radar.crear_borrador_bcp_anual(bigint,smallint)
 FROM PUBLIC,anon,authenticated,radar_app;
GRANT EXECUTE ON FUNCTION radar.crear_borrador_bcp_anual(bigint,smallint)
 TO radar_app;
COMMIT;
