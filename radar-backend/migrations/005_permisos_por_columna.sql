BEGIN;

-- La migración 003 dio INSERT y UPDATE sobre tablas completas. Aquí se limita a las columnas que
-- el backend realmente escribe, para que la base también impida cambiar, por ejemplo, el estado
-- de crédito o las renovaciones desde la edición de inventario.
-- Revocar el permiso de tabla también quita los permisos por columna que hubiera, por eso se otorgan todos de nuevo.

-- registros_gps ----------------------------------------------------------
REVOKE INSERT, UPDATE ON radar.registros_gps FROM radar_app;

-- Alta de equipo (routes/inventario.js). estado_contrato lo calcula el trigger, no se escribe.
GRANT INSERT (
  importacion_id, fila_excel, organizacion_id, datos_originales,
  imei, sim, operador, nombre_cliente, documento_cliente, telefono_1, telefono_2,
  modelo_gps, tipo_vehiculo, modelo_vehiculo, placa, chasis, motor,
  sucursal, comercial, estado_gps, notas,
  fecha_entrega, fecha_activacion, fecha_inicio_contrato, fecha_fin_contrato, importe_contrato
) ON radar.registros_gps TO radar_app;

-- Edición de equipo (routes/inventario.js): no incluye fechas ni importe del contrato.
GRANT UPDATE (
  imei, sim, operador, nombre_cliente, documento_cliente, telefono_1, telefono_2,
  modelo_gps, tipo_vehiculo, modelo_vehiculo, placa, chasis, motor,
  sucursal, comercial, estado_gps, notas, fecha_entrega, fecha_activacion
) ON radar.registros_gps TO radar_app;

-- Renovar contrato (services/renovaciones.js): único camino para cambiar vencimiento y estado de renovación.
GRANT UPDATE (
  fecha_fin_contrato, estado_renovacion_2025, estado_renovacion_2026,
  estado_renovacion_2027, estado_renovacion_2028
) ON radar.registros_gps TO radar_app;

-- importaciones ----------------------------------------------------------
-- El inventario crea la "importación" manual de cada organización y actualiza sus contadores.
REVOKE INSERT, UPDATE ON radar.importaciones FROM radar_app;
GRANT INSERT (organizacion_id, archivo, sha256) ON radar.importaciones TO radar_app;
GRANT UPDATE (filas_leidas, filas_importadas) ON radar.importaciones TO radar_app;

COMMIT;
