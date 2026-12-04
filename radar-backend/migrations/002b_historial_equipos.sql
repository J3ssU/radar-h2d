BEGIN;

-- Historial de altas y ediciones de equipos. La tabla ya existe en el Supabase del proyecto (se creó a mano);
-- este script permite reinstalar desde cero y es seguro de repetir.
-- Requiere el rol radar_app y las funciones radar.rol_actual() y radar.usuario_actual() (acceso por roles).
-- Debe aplicarse antes de 004_historial_inventario.sql.
CREATE TABLE IF NOT EXISTS radar.historial_equipos (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  registro_id bigint NOT NULL REFERENCES radar.registros_gps(id),
  creado_en timestamptz NOT NULL DEFAULT clock_timestamp(),
  usuario_id uuid NOT NULL,
  usuario_email text NOT NULL,
  accion text NOT NULL CHECK (accion IN ('alta', 'edicion')),
  anterior jsonb,
  nuevo jsonb NOT NULL
);

CREATE INDEX IF NOT EXISTS historial_equipos_registro_idx
  ON radar.historial_equipos (registro_id, creado_en DESC, id DESC);

ALTER TABLE radar.historial_equipos ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON radar.historial_equipos FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT ON radar.historial_equipos TO radar_app;

DROP POLICY IF EXISTS miembros_lectura ON radar.historial_equipos;
CREATE POLICY miembros_lectura ON radar.historial_equipos FOR SELECT TO radar_app
  USING ((SELECT radar.rol_actual()) IS NOT NULL);

DROP POLICY IF EXISTS equipos_historial_insertar ON radar.historial_equipos;
CREATE POLICY equipos_historial_insertar ON radar.historial_equipos FOR INSERT TO radar_app
  WITH CHECK (
    (SELECT radar.rol_actual()) IN ('admin', 'cobrador')
    AND usuario_id = radar.usuario_actual()
    AND usuario_email = (NULLIF(current_setting('request.jwt.claims', true), '')::jsonb ->> 'email')
  );

COMMIT;
