-- 007 | Restringe la lectura de cuarentena a admin y cobrador.
-- No modifica ni elimina las filas de cuarentena.
BEGIN;

DO $$
BEGIN
  IF to_regclass('radar.cuarentena_demo_20261202') IS NULL THEN
    RAISE EXCEPTION 'Falta radar.cuarentena_demo_20261202; aplicar primero 006';
  END IF;
END $$;

DROP POLICY IF EXISTS lectura_cuarentena_operativa
  ON radar.cuarentena_demo_20261202;

CREATE POLICY lectura_cuarentena_operativa
  ON radar.cuarentena_demo_20261202
  FOR SELECT TO radar_app
  USING ((SELECT radar.rol_actual()) IN ('admin', 'cobrador'));

COMMIT;
