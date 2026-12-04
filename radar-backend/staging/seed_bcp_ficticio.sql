-- EXCLUSIVAMENTE staging VACIO. PROHIBIDO EN PRODUCCION.
-- Fija 3 organizaciones con IDs 10,20,30 para demostrar que BCP no usa ID 3.
-- Genera 224 registros FICTICIOS en cuarentena: NO COPIA DATOS PERSONALES.
-- Precondiciones: esquema radar base + migraciones 000..008 aplicadas.
BEGIN;
DO $guard$
BEGIN
 IF to_regclass('radar.registros_gps') IS NULL OR
    to_regclass('radar.cuarentena_demo_20261202') IS NULL OR
    to_regclass('radar.bcp_configuracion') IS NULL THEN
   RAISE EXCEPTION 'Staging no tiene el esquema y migraciones requeridas';
 END IF;
 IF EXISTS(SELECT 1 FROM radar.registros_gps LIMIT 1) OR
    EXISTS(SELECT 1 FROM radar.cuarentena_demo_20261202 LIMIT 1) OR
    EXISTS(SELECT 1 FROM radar.bcp_ordenes_anuales LIMIT 1) THEN
   RAISE EXCEPTION 'SEED CANCELADO: el proyecto contiene datos; NO ejecutar en produccion';
 END IF;
 IF EXISTS(SELECT 1 FROM radar.organizaciones LIMIT 1) THEN
   RAISE EXCEPTION 'SEED CANCELADO: la lista de organizaciones no esta vacia';
 END IF;
END $guard$;

INSERT INTO radar.organizaciones(id,nombre) VALUES
  (10,'FREMAR'),(20,'PEDIDOS YA'),(30,'RADAR GPS');

UPDATE radar.bcp_configuracion
SET organizacion_id=30, monto_maximo_bs=5000.00,
    periodos_habilitados=ARRAY[2026,2027]::smallint[],
    modo='PRUEBAS',pagos_reales_habilitados=false,banco_autorizado=false,
    actualizado_en=now()
WHERE clave='RADAR_H2D_ANUAL';

DO $fixture$
DECLARE
 imp_radar bigint; imp_fremar bigint; imp_pedidos bigint;
 id_protegido bigint; id_nuevo bigint; contador integer;
BEGIN
 INSERT INTO radar.importaciones(organizacion_id,archivo,sha256)
 VALUES(30,'STAGING_FICTICIO_RADAR_GPS.csv',repeat('a',64))
 RETURNING id INTO imp_radar;
 INSERT INTO radar.importaciones(organizacion_id,archivo,sha256)
 VALUES(10,'STAGING_FICTICIO_FREMAR.csv',repeat('b',64))
 RETURNING id INTO imp_fremar;
 INSERT INTO radar.importaciones(organizacion_id,archivo,sha256)
 VALUES(20,'STAGING_FICTICIO_PEDIDOS.csv',repeat('c',64))
 RETURNING id INTO imp_pedidos;

 -- Cobro elegible 2026 de Bs 350
 INSERT INTO radar.registros_gps(importacion_id,fila_excel,organizacion_id,datos_originales,imei,nombre_cliente,importe_contrato,estado_renovacion_2026,fecha_fin_contrato)
 VALUES(imp_radar,1,30,'{"staging":true,"caso":"elegible_2026"}'::jsonb,
 '900000000000001','STAGING COBRAR 350',350,'COBRAR','2026-12-31');

 -- Renovación 2027 elegible por Bs 290
 INSERT INTO radar.registros_gps(importacion_id,fila_excel,organizacion_id,datos_originales,imei,nombre_cliente,importe_contrato,estado_renovacion_2027,fecha_fin_contrato)
 VALUES(imp_radar,2,30,'{"staging":true,"caso":"elegible_2027"}'::jsonb,
 '900000000000002','STAGING COBRAR 290',290,'COBRAR','2027-12-31');

 -- 2028 está físicamente en registros_gps, pero NO habilitado por la configuracion.
 INSERT INTO radar.registros_gps(importacion_id,fila_excel,organizacion_id,datos_originales,imei,nombre_cliente,importe_contrato,estado_renovacion_2028,fecha_fin_contrato)
 VALUES(imp_radar,3,30,'{"staging":true,"caso":"2028_desactivado"}'::jsonb,
 '900000000000003','STAGING 2028 DESACTIVADO',330,'COBRAR','2028-12-31');

 -- Contrato por encima del umbral configurable de Bs 5000.
 INSERT INTO radar.registros_gps(importacion_id,fila_excel,organizacion_id,datos_originales,imei,nombre_cliente,importe_contrato,estado_renovacion_2026,fecha_fin_contrato)
 VALUES(imp_radar,4,30,'{"staging":true,"caso":"sobre_limite"}'::jsonb,
 '900000000000004','STAGING IMPORTE ALTO',5500,'COBRAR','2026-12-31');

 -- Ya renovado: no aparecerá como deuda.
 INSERT INTO radar.registros_gps(importacion_id,fila_excel,organizacion_id,datos_originales,imei,nombre_cliente,importe_contrato,estado_renovacion_2026,fecha_fin_contrato)
 VALUES(imp_radar,5,30,'{"staging":true,"caso":"renovado"}'::jsonb,
 '900000000000005','STAGING YA RENOVADO',350,'RENOVADO','2027-12-31');

 -- FREMAR: facturacion mensual, nunca cobro QR anual.
 INSERT INTO radar.registros_gps(importacion_id,fila_excel,organizacion_id,datos_originales,imei,nombre_cliente,importe_contrato,estado_renovacion_2026)
 VALUES(imp_fremar,1,10,'{"staging":true}'::jsonb,
 '900000000001001','STAGING FREMAR 20',20,'COBRAR');
 INSERT INTO radar.registros_gps(importacion_id,fila_excel,organizacion_id,datos_originales,imei,nombre_cliente,importe_contrato,estado_renovacion_2026)
 VALUES(imp_fremar,2,10,'{"staging":true}'::jsonb,
 '900000000001002','STAGING FREMAR 2250',22.50,'COBRAR');

 -- Pedidos Ya: monto anual pero no es la organización activa.
 INSERT INTO radar.registros_gps(importacion_id,fila_excel,organizacion_id,datos_originales,imei,nombre_cliente,importe_contrato,estado_renovacion_2026)
 VALUES(imp_pedidos,1,20,'{"staging":true}'::jsonb,
 '900000000002001','STAGING PEDIDOS YA',290,'COBRAR');

 -- 224 casos ficticios equivalentes a pendientes de cuarentena.
 FOR contador IN 1..224 LOOP
   INSERT INTO radar.registros_gps(
     importacion_id,fila_excel,organizacion_id,datos_originales,imei,
     nombre_cliente,importe_contrato,estado_renovacion_2026,fecha_fin_contrato
   ) VALUES (
     imp_radar,100+contador,30,
     jsonb_build_object('staging',true,'caso','cuarentena','numero',contador),
     '9'||lpad((10000+contador)::text,14,'0'),
     'STAGING CUARENTENA '||contador,250,'COBRAR','2026-12-31'
   ) RETURNING id INTO id_nuevo;
   INSERT INTO radar.cuarentena_demo_20261202
     (registro_id,motivos,registro_original,estado)
   VALUES(id_nuevo,
     CASE WHEN contador%2=0 THEN ARRAY['IMEI_REPETIDO']::text[]
          ELSE ARRAY['PLACA_POR_VALIDAR']::text[] END,
     jsonb_build_object('staging',true,'numero',contador),'pendiente');
 END LOOP;
END $fixture$;

DO $check$
DECLARE n integer;
BEGIN
 SELECT COUNT(*) INTO n FROM radar.cuarentena_demo_20261202 WHERE estado='pendiente';
 IF n<>224 THEN RAISE EXCEPTION 'Se esperaban 224 casos ficticios de cuarentena, hay %',n; END IF;
 IF (SELECT count(*) FROM radar.v_bcp_candidatos_anuales)>2 THEN
    RAISE EXCEPTION 'Se están incluyendo candidatos no elegibles';
 END IF;
 IF EXISTS(SELECT 1 FROM radar.v_bcp_candidatos_anuales WHERE organizacion_id<>30) THEN
    RAISE EXCEPTION 'No filtró por ID configurable de staging';
 END IF;
END $check$;
COMMIT;
