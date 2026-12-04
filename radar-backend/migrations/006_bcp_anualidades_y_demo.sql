-- 006 | RADAR H2D | BCP: cobros ANUALES y prueba universitaria de Bs 1
-- Dependencias: 000-005 + radar.registros_gps con datos importados.
-- NO lleva credenciales. NO cobra, NO renueva contratos reales y NO activa banca.
-- IMPORTANTE: los 224 registros en cuarentena son DATOS, no se recrean en esta migracion.
-- En otro ambiente reconciliar esos registros antes de habilitar borradores.
BEGIN;
CREATE SCHEMA IF NOT EXISTS radar;
DO $$
BEGIN
  IF to_regclass('radar.registros_gps') IS NULL OR
     to_regprocedure('radar.usuario_actual()') IS NULL OR
     to_regprocedure('radar.rol_actual()') IS NULL THEN
    RAISE EXCEPTION 'Ejecutar primero migraciones 000-005 y cargar registros_gps';
  END IF;
END $$;

-- Dependencia de seleccion de candidatos: esquema versionado; la cuarentena
-- existente conserva sus filas y el CREATE IF NOT EXISTS no las altera.
CREATE TABLE IF NOT EXISTS radar.cuarentena_demo_20261202 (
  registro_id bigint PRIMARY KEY,
  motivos text[] NOT NULL,
  registro_original jsonb NOT NULL,
  estado text NOT NULL DEFAULT 'pendiente' CHECK (estado IN ('pendiente','validado')),
  observaciones text,
  archivado_en timestamptz NOT NULL DEFAULT now(),
  revisado_en timestamptz
);
ALTER TABLE radar.cuarentena_demo_20261202 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON radar.cuarentena_demo_20261202 FROM PUBLIC,anon,authenticated;
GRANT SELECT ON radar.cuarentena_demo_20261202 TO radar_app;
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='radar' AND tablename='cuarentena_demo_20261202' AND policyname='lectura_cuarentena_operativa') THEN
    CREATE POLICY lectura_cuarentena_operativa ON radar.cuarentena_demo_20261202
      FOR SELECT TO radar_app USING ((SELECT radar.rol_actual()) IS NOT NULL);
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS radar.bcp_configuracion (
  clave text PRIMARY KEY CHECK(clave='RADAR_H2D_ANUAL'),
  modo text NOT NULL DEFAULT 'PRUEBAS' CHECK(modo IN ('PRUEBAS','PRODUCCION')),
  pagos_reales_habilitados boolean NOT NULL DEFAULT false,
  banco_autorizado boolean NOT NULL DEFAULT false,
  observaciones text NOT NULL DEFAULT 'Pendiente contrato BCP y credenciales API empresariales',
  actualizado_en timestamptz NOT NULL DEFAULT now(),
  CHECK (NOT pagos_reales_habilitados OR (banco_autorizado AND modo='PRODUCCION'))
);
INSERT INTO radar.bcp_configuracion (clave)
VALUES ('RADAR_H2D_ANUAL') ON CONFLICT (clave) DO NOTHING;

CREATE TABLE IF NOT EXISTS radar.bcp_ordenes_anuales (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  registro_id bigint NOT NULL REFERENCES radar.registros_gps(id) ON DELETE RESTRICT,
  periodo smallint NOT NULL CHECK(periodo BETWEEN 2025 AND 2100),
  concepto text NOT NULL DEFAULT 'RENOVACION_ANUAL_GPS' CHECK(concepto='RENOVACION_ANUAL_GPS'),
  monto_bs numeric(12,2) NOT NULL CHECK(monto_bs>0),
  moneda text NOT NULL DEFAULT 'BOB' CHECK(moneda='BOB'),
  proveedor text NOT NULL DEFAULT 'BCP_BOLIVIA' CHECK(proveedor='BCP_BOLIVIA'),
  referencia text NOT NULL UNIQUE DEFAULT ('H2D-' || upper(replace(gen_random_uuid()::text,'-',''))),
  modo text NOT NULL DEFAULT 'PRUEBAS' CHECK(modo IN ('PRUEBAS','PRODUCCION')),
  estado text NOT NULL DEFAULT 'BORRADOR' CHECK(estado IN
    ('BORRADOR','APROBADO','QR_EMITIDO','PENDIENTE_CONFIRMACION','PAGADO','RECHAZADO','EXPIRADO','CANCELADO','ERROR')),
  referencia_bcp text UNIQUE,
  qr_imagen text,
  qr_vence_en timestamptz,
  creado_por uuid,
  aprobado_por uuid,
  aprobado_en timestamptz,
  pago_confirmado_en timestamptz,
  importe_confirmado_bs numeric(12,2),
  creado_en timestamptz NOT NULL DEFAULT now(),
  actualizado_en timestamptz NOT NULL DEFAULT now(),
  CHECK(estado<>'PAGADO' OR (modo='PRODUCCION' AND referencia_bcp IS NOT NULL
        AND pago_confirmado_en IS NOT NULL AND importe_confirmado_bs=monto_bs)),
  CHECK(modo<>'PRUEBAS' OR estado<>'PAGADO')
);
CREATE UNIQUE INDEX IF NOT EXISTS bcp_anual_unica_orden_abierta
  ON radar.bcp_ordenes_anuales (registro_id,periodo)
  WHERE estado IN ('BORRADOR','APROBADO','QR_EMITIDO','PENDIENTE_CONFIRMACION','PAGADO');
CREATE INDEX IF NOT EXISTS bcp_anual_por_estado
  ON radar.bcp_ordenes_anuales(estado,creado_en DESC);

CREATE TABLE IF NOT EXISTS radar.bcp_eventos_pago (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  orden_id uuid NOT NULL REFERENCES radar.bcp_ordenes_anuales(id) ON DELETE RESTRICT,
  tipo text NOT NULL CHECK(tipo IN
    ('SOLICITUD','QR_EMITIDO','CONSULTA_ESTADO','PAGO_CONFIRMADO_BANCO','RECHAZO','ERROR','AUDITORIA')),
  referencia_banco text,
  importe_bs numeric(12,2),
  identificador_evento_banco text UNIQUE,
  detalle jsonb NOT NULL DEFAULT '{}'::jsonb,
  registrado_en timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS bcp_eventos_orden_fecha
  ON radar.bcp_eventos_pago (orden_id,registrado_en DESC);

CREATE TABLE IF NOT EXISTS radar.demo_qr_bcp_universidad (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  codigo text NOT NULL UNIQUE DEFAULT 'QR-1-BOB-UNIVERSIDAD',
  nombre_cliente text NOT NULL DEFAULT 'CLIENTE DE PRUEBA',
  imei_demo text NOT NULL DEFAULT '000000000000000',
  monto_bs numeric(10,2) NOT NULL DEFAULT 1.00 CHECK(monto_bs=1.00),
  moneda text NOT NULL DEFAULT 'BOB' CHECK(moneda='BOB'),
  concepto text NOT NULL DEFAULT 'Prueba de renovación anual GPS',
  periodo smallint NOT NULL DEFAULT 2026,
  estado text NOT NULL DEFAULT 'PENDIENTE' CHECK(estado IN ('PENDIENTE','RENOVADO_DEMO')),
  confirmado_mediante text NOT NULL DEFAULT 'SIN_CONFIRMAR'
    CHECK(confirmado_mediante IN ('SIN_CONFIRMAR','VERIFICACION_MANUAL_BCP')),
  codigo_transaccion_bcp text,
  confirmado_por uuid,
  confirmado_en timestamptz,
  renovado_hasta date,
  creado_en timestamptz NOT NULL DEFAULT now(),
  actualizado_en timestamptz NOT NULL DEFAULT now(),
  CHECK(
    (estado='PENDIENTE' AND confirmado_mediante='SIN_CONFIRMAR' AND confirmado_por IS NULL
     AND confirmado_en IS NULL AND renovado_hasta IS NULL)
    OR
    (estado='RENOVADO_DEMO' AND confirmado_mediante='VERIFICACION_MANUAL_BCP'
     AND codigo_transaccion_bcp IS NOT NULL AND confirmado_por IS NOT NULL
     AND confirmado_en IS NOT NULL AND renovado_hasta IS NOT NULL)
  )
);
INSERT INTO radar.demo_qr_bcp_universidad(codigo,nombre_cliente,imei_demo,monto_bs)
VALUES('QR-1-BOB-UNIVERSIDAD','CLIENTE DE PRUEBA','000000000000000',1.00)
ON CONFLICT (codigo) DO NOTHING;

-- RLS / minimo privilegio: el servidor usa radar_app, NO anon/authenticated.
ALTER TABLE radar.bcp_configuracion ENABLE ROW LEVEL SECURITY;
ALTER TABLE radar.bcp_ordenes_anuales ENABLE ROW LEVEL SECURITY;
ALTER TABLE radar.bcp_eventos_pago ENABLE ROW LEVEL SECURITY;
ALTER TABLE radar.demo_qr_bcp_universidad ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON
 radar.bcp_configuracion,radar.bcp_ordenes_anuales,
 radar.bcp_eventos_pago,radar.demo_qr_bcp_universidad
FROM PUBLIC,anon,authenticated,radar_app;
GRANT SELECT ON radar.bcp_ordenes_anuales,radar.demo_qr_bcp_universidad TO radar_app;

DO $$
BEGIN
  IF NOT EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='radar' AND tablename='bcp_ordenes_anuales' AND policyname='bcp_ordenes_solo_personal') THEN
    CREATE POLICY bcp_ordenes_solo_personal ON radar.bcp_ordenes_anuales
      FOR SELECT TO radar_app USING((SELECT radar.rol_actual()) IN ('admin','cobrador'));
  END IF;
  IF NOT EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='radar' AND tablename='demo_qr_bcp_universidad' AND policyname='demo_qr_bcp_ver_personal') THEN
    CREATE POLICY demo_qr_bcp_ver_personal ON radar.demo_qr_bcp_universidad
      FOR SELECT TO radar_app USING((SELECT radar.rol_actual()) IN ('admin','cobrador'));
  END IF;
END $$;

-- SECURITY INVOKER asegura que el acceso a tablas respete RLS del usuario.
-- Defensa adicional: lector NO puede listar candidatos aunque pueda ver inventario.
CREATE OR REPLACE VIEW radar.v_bcp_candidatos_anuales WITH (security_invoker=true) AS
SELECT r.id AS registro_id,r.organizacion_id,r.nombre_cliente,r.imei,
       r.fecha_fin_contrato,r.estado_contrato,p.periodo,
       p.estado_renovacion AS estado_renovacion_original,
       r.importe_contrato::numeric(12,2) AS monto_anual_bs,'BOB'::text AS moneda,
       'PENDIENTE_REVISION_Y_APROBACION'::text AS preparacion
FROM radar.registros_gps r
CROSS JOIN LATERAL (
 VALUES(2026::smallint,r.estado_renovacion_2026),
       (2027::smallint,r.estado_renovacion_2027)
) AS p(periodo,estado_renovacion)
WHERE (SELECT radar.rol_actual()) IN ('admin','cobrador')
 AND r.organizacion_id=3 AND r.importe_contrato>0 AND r.importe_contrato<=100000
 AND upper(btrim(p.estado_renovacion))='COBRAR'
 AND NOT EXISTS(SELECT 1 FROM radar.cuarentena_demo_20261202 q
                WHERE q.registro_id=r.id AND q.estado='pendiente')
 AND NOT EXISTS(SELECT 1 FROM radar.bcp_ordenes_anuales o
                WHERE o.registro_id=r.id AND o.periodo=p.periodo
                AND o.estado NOT IN ('CANCELADO','RECHAZADO','EXPIRADO'));

CREATE OR REPLACE VIEW radar.v_bcp_panel_anual WITH (security_invoker=true) AS
SELECT o.id,o.registro_id,r.nombre_cliente,r.imei,o.periodo,o.concepto,
       o.monto_bs,o.moneda,o.proveedor,o.referencia,o.modo,o.estado,
       o.referencia_bcp,o.qr_vence_en,o.creado_en,o.pago_confirmado_en
FROM radar.bcp_ordenes_anuales o JOIN radar.registros_gps r ON r.id=o.registro_id;

REVOKE ALL ON radar.v_bcp_candidatos_anuales,radar.v_bcp_panel_anual
 FROM PUBLIC,anon,authenticated,radar_app;
GRANT SELECT ON radar.v_bcp_candidatos_anuales,radar.v_bcp_panel_anual TO radar_app;

-- Solo personal autorizado puede crear borradores; monto tomado del contrato, nunca del frontend.
CREATE OR REPLACE FUNCTION radar.crear_borrador_bcp_anual(
 p_registro_id bigint,p_periodo smallint
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_usuario uuid; v_rol text; v_r radar.registros_gps%ROWTYPE;
        v_orden uuid; v_flag text;
BEGIN
 v_usuario:=radar.usuario_actual(); v_rol:=radar.rol_actual();
 IF v_usuario IS NULL OR v_rol IS NULL OR v_rol NOT IN ('admin','cobrador') THEN
   RAISE EXCEPTION 'Acceso no autorizado' USING ERRCODE='42501';
 END IF;
 IF p_periodo IS NULL OR p_periodo NOT IN (2026,2027) THEN
   RAISE EXCEPTION 'Periodo anual no habilitado' USING ERRCODE='22023';
 END IF;
 SELECT * INTO v_r FROM radar.registros_gps
  WHERE id=p_registro_id AND organizacion_id=3 FOR SHARE;
 IF NOT FOUND OR v_r.importe_contrato IS NULL OR
    v_r.importe_contrato<=0 OR v_r.importe_contrato>100000 THEN
    RAISE EXCEPTION 'Registro anual no elegible' USING ERRCODE='22023';
 END IF;
 IF EXISTS(SELECT 1 FROM radar.cuarentena_demo_20261202 q
           WHERE q.registro_id=v_r.id AND q.estado='pendiente') THEN
    RAISE EXCEPTION 'Registro apartado para validar' USING ERRCODE='22023';
 END IF;
 v_flag:=CASE WHEN p_periodo=2026 THEN v_r.estado_renovacion_2026
              ELSE v_r.estado_renovacion_2027 END;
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

-- Demo Bs 1 aislada. NO se conecta a contratos ni pagos de produccion.
CREATE OR REPLACE FUNCTION radar.personalizar_demo_qr_bcp(
 p_nombre text,p_imei text
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_id uuid;
BEGIN
 IF radar.usuario_actual() IS NULL OR radar.rol_actual() IS DISTINCT FROM 'admin' THEN
  RAISE EXCEPTION 'Solo administradores' USING ERRCODE='42501';
 END IF;
 IF p_nombre IS NULL OR length(btrim(p_nombre)) NOT BETWEEN 3 AND 110 THEN
  RAISE EXCEPTION 'Nombre no valido' USING ERRCODE='22023';
 END IF;
 IF p_imei IS NULL OR p_imei !~ '^[0-9]{15}$' THEN
  RAISE EXCEPTION 'IMEI de 15 digitos obligatorio' USING ERRCODE='22023';
 END IF;
 IF EXISTS(SELECT 1 FROM radar.registros_gps WHERE imei=p_imei) THEN
  RAISE EXCEPTION 'IMEI real no permitido' USING ERRCODE='22023';
 END IF;
 UPDATE radar.demo_qr_bcp_universidad
 SET nombre_cliente=btrim(p_nombre),imei_demo=p_imei,actualizado_en=now()
 WHERE codigo='QR-1-BOB-UNIVERSIDAD' AND estado='PENDIENTE'
 RETURNING id INTO v_id;
 IF v_id IS NULL THEN
  RAISE EXCEPTION 'Demo completada o ausente';
 END IF;
 RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION radar.confirmar_manual_demo_qr_bcp(
 p_codigo_transaccion text,p_comprobado_en_bcp boolean
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_id uuid;
BEGIN
 IF radar.usuario_actual() IS NULL OR radar.rol_actual() IS DISTINCT FROM 'admin' THEN
  RAISE EXCEPTION 'Solo administradores' USING ERRCODE='42501';
 END IF;
 IF p_comprobado_en_bcp IS DISTINCT FROM TRUE THEN
  RAISE EXCEPTION 'Debes comprobar personalmente el abono real de Bs 1 en BCP';
 END IF;
 IF p_codigo_transaccion IS NULL OR
    length(btrim(p_codigo_transaccion)) NOT BETWEEN 4 AND 100 OR
    p_codigo_transaccion ~ '[[:cntrl:]]' THEN
  RAISE EXCEPTION 'Referencia BCP invalida' USING ERRCODE='22023';
 END IF;
 UPDATE radar.demo_qr_bcp_universidad SET
  estado='RENOVADO_DEMO',confirmado_mediante='VERIFICACION_MANUAL_BCP',
  codigo_transaccion_bcp=btrim(p_codigo_transaccion),
  confirmado_por=radar.usuario_actual(),confirmado_en=now(),
  renovado_hasta=((now() AT TIME ZONE 'America/La_Paz')::date + interval '1 year')::date,
  actualizado_en=now()
 WHERE codigo='QR-1-BOB-UNIVERSIDAD' AND estado='PENDIENTE'
 RETURNING id INTO v_id;
 IF v_id IS NULL THEN RAISE EXCEPTION 'Prueba ya confirmada o inexistente'; END IF;
 RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION
 radar.crear_borrador_bcp_anual(bigint,smallint),
 radar.personalizar_demo_qr_bcp(text,text),
 radar.confirmar_manual_demo_qr_bcp(text,boolean)
 FROM PUBLIC,anon,authenticated,radar_app;
GRANT EXECUTE ON FUNCTION
 radar.crear_borrador_bcp_anual(bigint,smallint),
 radar.personalizar_demo_qr_bcp(text,text),
 radar.confirmar_manual_demo_qr_bcp(text,boolean) TO radar_app;
COMMIT;
