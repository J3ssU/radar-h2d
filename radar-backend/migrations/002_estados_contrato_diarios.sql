BEGIN;

-- Supabase Cron usa pg_cron. El proyecto ya tiene la extensión disponible,
-- pero esta migración la habilita para que el trabajo sea versionable.
CREATE EXTENSION IF NOT EXISTS pg_cron WITH SCHEMA pg_catalog;
GRANT USAGE ON SCHEMA cron TO postgres;
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA cron TO postgres;

-- Este estado describe el vencimiento del contrato, no el pago ni la renovación.
ALTER TABLE radar.registros_gps
  ADD COLUMN IF NOT EXISTS estado_contrato text;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'registros_gps_estado_contrato_check'
      AND conrelid = 'radar.registros_gps'::regclass
  ) THEN
    ALTER TABLE radar.registros_gps
      ADD CONSTRAINT registros_gps_estado_contrato_check
      CHECK (estado_contrato IN ('Sin fecha', 'Vencido', 'Por vencer', 'Vigente'));
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION radar.calcular_estado_contrato(p_fecha_fin date, p_hoy date)
RETURNS text
LANGUAGE sql
IMMUTABLE
PARALLEL SAFE
AS $$
  SELECT CASE
    WHEN p_fecha_fin IS NULL THEN 'Sin fecha'
    WHEN p_fecha_fin < p_hoy THEN 'Vencido'
    WHEN p_fecha_fin <= p_hoy + 30 THEN 'Por vencer'
    ELSE 'Vigente'
  END;
$$;

CREATE OR REPLACE FUNCTION radar.sincronizar_estado_contrato()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.estado_contrato := radar.calcular_estado_contrato(
    NEW.fecha_fin_contrato,
    (now() AT TIME ZONE 'America/La_Paz')::date
  );
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS registros_gps_estado_contrato_trigger ON radar.registros_gps;
CREATE TRIGGER registros_gps_estado_contrato_trigger
  BEFORE INSERT OR UPDATE OF fecha_fin_contrato
  ON radar.registros_gps
  FOR EACH ROW
  EXECUTE FUNCTION radar.sincronizar_estado_contrato();

CREATE OR REPLACE FUNCTION radar.recalcular_estados_contrato()
RETURNS integer
LANGUAGE plpgsql
AS $$
DECLARE
  v_hoy date := (now() AT TIME ZONE 'America/La_Paz')::date;
  v_actualizados integer;
BEGIN
  UPDATE radar.registros_gps AS r
  SET estado_contrato = radar.calcular_estado_contrato(r.fecha_fin_contrato, v_hoy)
  WHERE r.estado_contrato IS DISTINCT FROM
        radar.calcular_estado_contrato(r.fecha_fin_contrato, v_hoy);

  GET DIAGNOSTICS v_actualizados = ROW_COUNT;
  RETURN v_actualizados;
END;
$$;

-- Actualiza los estados existentes al instalar la migración.
SELECT radar.recalcular_estados_contrato();

-- El job corre a las 04:05 UTC, equivalente a las 00:05 en La Paz.
-- Reemplazar el job por nombre permite volver a aplicar esta migración sin duplicarlo.
SELECT cron.unschedule(jobid)
FROM cron.job
WHERE jobname = 'radar-recalcular-estados-diario';

SELECT cron.schedule(
  'radar-recalcular-estados-diario',
  '5 4 * * *',
  'SELECT radar.recalcular_estados_contrato();'
);

-- La función de clasificación es inocua. El refresco que escribe datos queda
-- reservado para el propietario, que también será el usuario del job pg_cron.
REVOKE ALL ON FUNCTION radar.recalcular_estados_contrato() FROM PUBLIC, anon, authenticated, radar_app;
GRANT EXECUTE ON FUNCTION radar.recalcular_estados_contrato() TO postgres;

COMMIT;
