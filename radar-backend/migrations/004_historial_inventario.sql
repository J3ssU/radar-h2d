BEGIN;

-- historial_equipos fue creado en Radar_H2D con una identidad generada.
-- El backend registra el historial en la misma transacción que el cambio.
GRANT USAGE, SELECT ON SEQUENCE radar.historial_equipos_id_seq TO radar_app;

COMMIT;
