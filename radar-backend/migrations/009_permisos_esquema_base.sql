BEGIN;

ALTER TABLE radar.registros_gps ENABLE ROW LEVEL SECURITY;
ALTER TABLE radar.organizaciones ENABLE ROW LEVEL SECURITY;
ALTER TABLE radar.importaciones ENABLE ROW LEVEL SECURITY;

GRANT SELECT (id, nombre) ON radar.organizaciones TO radar_app;
GRANT SELECT (id, organizacion_id, archivo, sha256, filas_leidas, filas_importadas)
  ON radar.importaciones TO radar_app;
GRANT SELECT (
  id, xmin, importacion_id, organizacion_id, fila_excel, imei, sim, operador,
  nombre_cliente, documento_cliente, telefono_1, telefono_2, modelo_gps,
  tipo_vehiculo, modelo_vehiculo, placa, chasis, motor, sucursal, comercial,
  estado_gps, estado_credito, notas, estado_renovacion_2025, estado_renovacion_2026,
  estado_renovacion_2027, estado_renovacion_2028, estado_contrato,
  fecha_entrega, fecha_activacion, fecha_inicio_contrato, fecha_fin_contrato,
  importe_contrato, mes_registro, facturado
) ON radar.registros_gps TO radar_app;

CREATE POLICY app_009_gps_leer ON radar.registros_gps FOR SELECT TO radar_app
  USING ((SELECT radar.rol_actual()) IN ('admin', 'cobrador', 'lector'));
CREATE POLICY app_009_gps_insertar ON radar.registros_gps FOR INSERT TO radar_app
  WITH CHECK ((SELECT radar.rol_actual()) IN ('admin', 'cobrador'));
CREATE POLICY app_009_gps_actualizar ON radar.registros_gps FOR UPDATE TO radar_app
  USING ((SELECT radar.rol_actual()) IN ('admin', 'cobrador'))
  WITH CHECK ((SELECT radar.rol_actual()) IN ('admin', 'cobrador'));
CREATE POLICY app_009_organizaciones_leer ON radar.organizaciones FOR SELECT TO radar_app
  USING ((SELECT radar.rol_actual()) IN ('admin', 'cobrador', 'lector'));
CREATE POLICY app_009_importaciones_leer ON radar.importaciones FOR SELECT TO radar_app
  USING ((SELECT radar.rol_actual()) IN ('admin', 'cobrador', 'lector'));

ALTER TABLE radar.historial_renovaciones ADD COLUMN IF NOT EXISTS usuario_id uuid;
GRANT SELECT (id, registro_id, creado_en, responsable, identidad_verificada, motivo,
  anio, fecha_fin_anterior, fecha_fin_nueva, estado_anterior, estado_nuevo)
  ON radar.historial_renovaciones TO radar_app;
GRANT INSERT (registro_id, responsable, usuario_id, identidad_verificada, motivo,
  anio, fecha_fin_anterior, fecha_fin_nueva, estado_anterior, estado_nuevo)
  ON radar.historial_renovaciones TO radar_app;
CREATE POLICY app_009_renovaciones_leer ON radar.historial_renovaciones FOR SELECT TO radar_app
  USING ((SELECT radar.rol_actual()) IN ('admin', 'cobrador', 'lector'));
CREATE POLICY app_009_renovaciones_insertar ON radar.historial_renovaciones FOR INSERT TO radar_app
  WITH CHECK (
    (SELECT radar.rol_actual()) IN ('admin', 'cobrador')
    AND usuario_id = (SELECT radar.usuario_actual())
  );

COMMIT;
