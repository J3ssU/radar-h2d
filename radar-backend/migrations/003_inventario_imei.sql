BEGIN;

-- El backend se conecta como radar_app y aplica RLS con la sesión del usuario.
GRANT INSERT, UPDATE ON radar.registros_gps TO radar_app;
GRANT USAGE, SELECT ON SEQUENCE radar.registros_gps_id_seq TO radar_app;
GRANT INSERT, UPDATE ON radar.importaciones TO radar_app;
GRANT USAGE, SELECT ON SEQUENCE radar.importaciones_id_seq TO radar_app;

DROP POLICY IF EXISTS inventario_importaciones_insertar ON radar.importaciones;
CREATE POLICY inventario_importaciones_insertar
  ON radar.importaciones
  FOR INSERT TO radar_app
  WITH CHECK ((SELECT radar.rol_actual()) IN ('admin', 'cobrador'));

DROP POLICY IF EXISTS inventario_importaciones_actualizar ON radar.importaciones;
CREATE POLICY inventario_importaciones_actualizar
  ON radar.importaciones
  FOR UPDATE TO radar_app
  USING ((SELECT radar.rol_actual()) IN ('admin', 'cobrador'))
  WITH CHECK ((SELECT radar.rol_actual()) IN ('admin', 'cobrador'));

COMMIT;
