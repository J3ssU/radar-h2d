const { createHash } = require('node:crypto');
const express = require('express');
const { exigirRol } = require('../auth');
const { imeiValido, normalizarImei } = require('../services/imei');

const router = express.Router();
const ROLES_ESCRITURA = exigirRol('admin', 'cobrador');
const HASH_IMPORTACION_MANUAL = createHash('sha256').update('radar-h2d:inventario-manual:v1').digest('hex');

const CAMPOS_TEXTO = [
  'sim', 'operador', 'nombre_cliente', 'documento_cliente', 'telefono_1', 'telefono_2',
  'modelo_gps', 'tipo_vehiculo', 'modelo_vehiculo', 'placa', 'chasis', 'motor',
  'sucursal', 'comercial', 'estado_gps', 'notas',
];
const CAMPOS_FECHA = ['fecha_entrega', 'fecha_activacion', 'fecha_inicio_contrato', 'fecha_fin_contrato'];
const CAMPOS = [
  'imei', ...CAMPOS_TEXTO, ...CAMPOS_FECHA, 'importe_contrato',
];
// La fecha e importe de un contrato se cambian desde Renovar, que conserva historial.
const CAMPOS_EDITABLES = [
  'imei', ...CAMPOS_TEXTO, 'fecha_entrega', 'fecha_activacion',
];
const COLUMNAS_RESPUESTA = `
  r.id, r.organizacion_id, o.nombre as organizacion, r.imei, r.sim, r.operador,
  r.nombre_cliente, r.documento_cliente, r.telefono_1, r.telefono_2,
  r.modelo_gps, r.tipo_vehiculo, r.modelo_vehiculo, r.placa, r.chasis, r.motor,
  r.sucursal, r.comercial, r.estado_gps,
  r.fecha_entrega::text as fecha_entrega, r.fecha_activacion::text as fecha_activacion,
  r.fecha_inicio_contrato::text as fecha_inicio_contrato,
  r.fecha_fin_contrato::text as fecha_fin_contrato,
  r.estado_contrato, r.importe_contrato, r.notas, r.xmin::text as version`;

const responderError = (res, error) => {
  if (error.status) return res.status(error.status).json({ error: error.message, ...(error.detalles || {}) });
  if (error.code === '42501') return res.status(403).json({ error: 'Tu rol no permite realizar esta operación' });
  console.error('Error en inventario:', error.message);
  return res.status(500).json({ error: 'No se pudo completar la operación de inventario' });
};

function normalizarFecha(valor, campo) {
  if (valor == null || valor === '') return null;
  if (typeof valor !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(valor)) {
    throw Object.assign(new Error(`La fecha ${campo} no es válida`), { status: 400 });
  }
  const fecha = new Date(`${valor}T00:00:00Z`);
  if (!Number.isFinite(fecha.getTime()) || fecha.toISOString().slice(0, 10) !== valor) {
    throw Object.assign(new Error(`La fecha ${campo} no es válida`), { status: 400 });
  }
  return valor;
}

function normalizarTexto(campo, valor) {
  if (valor == null || valor === '') return null;
  if (typeof valor !== 'string' || valor.trim().length > (campo === 'notas' ? 2000 : 320)) {
    throw Object.assign(new Error(`El campo ${campo} no es válido o supera el límite`), { status: 400 });
  }
  return valor.trim() || null;
}

function exigirImeiValido(valor) {
  const imei = normalizarImei(valor);
  if (!imei) throw Object.assign(new Error('El IMEI debe tener 15 dígitos'), { status: 400 });
  if (!imeiValido(imei)) {
    throw Object.assign(new Error('El IMEI no es válido: el dígito de control no coincide. Revisa que lo hayas escrito bien.'), { status: 400 });
  }
  return imei;
}

// Solo valida los campos que llegan en la petición (los ausentes no se tocan).
function validarCambios(body) {
  const cambios = {};
  if (body?.imei !== undefined) {
    const imei = normalizarImei(body.imei);
    if (!imei) throw Object.assign(new Error('El IMEI debe tener 15 dígitos'), { status: 400 });
    cambios.imei = imei;
  }
  for (const campo of CAMPOS_TEXTO) if (body?.[campo] !== undefined) cambios[campo] = normalizarTexto(campo, body[campo]);
  for (const campo of ['fecha_entrega', 'fecha_activacion']) {
    if (body?.[campo] !== undefined) cambios[campo] = normalizarFecha(body[campo], campo);
  }
  return cambios;
}

function validarEquipo(body, crear) {
  const imei = exigirImeiValido(body?.imei);

  let organizacionId = null;
  if (crear) {
    organizacionId = Number(body.organizacion_id);
    if (!Number.isInteger(organizacionId) || organizacionId < 1) {
      throw Object.assign(new Error('Selecciona una organización'), { status: 400 });
    }
  }

  const equipo = { imei };
  for (const campo of CAMPOS_TEXTO) {
    equipo[campo] = normalizarTexto(campo, body[campo]);
  }
  for (const campo of CAMPOS_FECHA) equipo[campo] = normalizarFecha(body[campo], campo);

  const importe = body.importe_contrato;
  if (importe == null || importe === '') equipo.importe_contrato = null;
  else if (!Number.isFinite(Number(importe)) || Number(importe) < 0) {
    throw Object.assign(new Error('El importe del contrato no es válido'), { status: 400 });
  } else equipo.importe_contrato = Number(importe);

  return { equipo, organizacionId };
}

async function buscarDuplicados(db, imei, excluirId = null) {
  const params = [imei];
  const excluir = excluirId == null ? '' : (params.push(excluirId), `and r.id <> $${params.length}`);
  const { rows } = await db.query(
    `select r.id, r.imei, r.nombre_cliente, r.documento_cliente, r.placa,
            o.nombre as organizacion, r.fecha_fin_contrato::text as fecha_fin_contrato
     from radar.registros_gps r
     join radar.organizaciones o on o.id = r.organizacion_id
     where regexp_replace(coalesce(r.imei, ''), '[^0-9]', '', 'g') = $1 ${excluir}
     order by r.id limit 50`,
    params,
  );
  return rows;
}

async function comprobarDuplicados(db, imei, excluirId, confirmar) {
  const duplicados = await buscarDuplicados(db, imei, excluirId);
  if (duplicados.length && !confirmar) {
    throw Object.assign(new Error('Ese IMEI ya está registrado. Revisa los equipos encontrados antes de continuar.'), {
      status: 409,
      detalles: { duplicados },
    });
  }
  return duplicados;
}

async function buscarOCrearImportacionManual(client, organizacionId) {
  // Una fila de importación identificable conserva el origen y la unicidad por archivo/fila.
  await client.query('select pg_advisory_xact_lock(72849202, $1::integer)', [organizacionId]);
  let { rows } = await client.query(
    'select id from radar.importaciones where organizacion_id = $1 and sha256 = $2 for update',
    [organizacionId, HASH_IMPORTACION_MANUAL],
  );
  if (rows.length) return rows[0].id;

  ({ rows } = await client.query(
    `insert into radar.importaciones (organizacion_id, archivo, sha256)
     values ($1, 'Inventario manual', $2) returning id`,
    [organizacionId, HASH_IMPORTACION_MANUAL],
  ));
  return rows[0].id;
}

async function siguienteFila(client, importacionId) {
  const { rows } = await client.query(
    'select coalesce(max(fila_excel), 0) + 1 as fila from radar.registros_gps where importacion_id = $1',
    [importacionId],
  );
  return rows[0].fila;
}

async function transaccion(db, trabajo) {
  const client = await db.connect();
  try {
    await client.query('BEGIN');
    const resultado = await trabajo(client);
    await client.query('COMMIT');
    return resultado;
  } catch (error) {
    await client.query('ROLLBACK').catch(() => {});
    throw error;
  } finally {
    client.release();
  }
}

router.get('/organizaciones', async (req, res) => {
  try {
    const { rows } = await req.db.query('select id, nombre from radar.organizaciones order by nombre');
    res.json({ organizaciones: rows });
  } catch (error) {
    responderError(res, error);
  }
});

// Devuelve un equipo por IMEI; si hay registros repetidos, entrega todos para poder revisarlos.
router.get('/equipos', async (req, res) => {
  const imei = normalizarImei(String(req.query.imei || ''));
  if (!imei) return res.status(400).json({ error: 'Escribe o escanea un IMEI de 15 dígitos' });
  try {
    const equipos = await buscarDuplicados(req.db, imei);
    res.json({ equipos, encontrado: equipos.length > 0, duplicado: equipos.length > 1 });
  } catch (error) {
    responderError(res, error);
  }
});

router.get('/clientes', async (req, res) => {
  const texto = String(req.query.q || '').trim().slice(0, 80);
  if (texto.length < 2) return res.json({ clientes: [] });
  try {
    const { rows } = await req.db.query(
      `with clientes as (
         select coalesce(
                  nullif(regexp_replace(lower(trim(documento_cliente)), '[[:space:]]', '', 'g'), ''),
                  'nombre:' || lower(trim(nombre_cliente))
                ) as clave,
                max(nullif(trim(nombre_cliente), '')) as nombre,
                max(nullif(trim(documento_cliente), '')) as documento,
                max(nullif(trim(telefono_1), '')) as telefono_1,
                max(nullif(trim(telefono_2), '')) as telefono_2,
                count(*)::int as equipos
         from radar.registros_gps
         where nullif(trim(nombre_cliente), '') is not null
         group by 1
       )
       select nombre, documento, telefono_1, telefono_2, equipos
       from clientes
       where nombre ilike $1 or documento ilike $1
       order by nombre limit 20`,
      [`%${texto.replace(/[\\%_]/g, '\\$&')}%`],
    );
    res.json({ clientes: rows });
  } catch (error) {
    responderError(res, error);
  }
});

router.get('/equipos/:id', async (req, res) => {
  if (!/^\d{1,12}$/.test(req.params.id)) return res.status(400).json({ error: 'Identificador no válido' });
  try {
    const { rows } = await req.db.query(
      `select ${COLUMNAS_RESPUESTA}
       from radar.registros_gps r join radar.organizaciones o on o.id = r.organizacion_id
       where r.id = $1`,
      [req.params.id],
    );
    if (!rows.length) return res.status(404).json({ error: 'No existe ese equipo' });
    res.json({ equipo: rows[0] });
  } catch (error) {
    responderError(res, error);
  }
});

router.post('/equipos', ROLES_ESCRITURA, async (req, res) => {
  let datos;
  try {
    datos = validarEquipo(req.body, true);
    const confirmar = req.body?.confirmar_duplicado === true;
    const resultado = await transaccion(req.db, async (client) => {
      const duplicados = await comprobarDuplicados(client, datos.equipo.imei, null, confirmar);
      const importacionId = await buscarOCrearImportacionManual(client, datos.organizacionId);
      const fila = await siguienteFila(client, importacionId);
      const original = JSON.stringify({ origen: 'inventario_manual', capturado_por: req.usuario.email });
      const columnas = ['importacion_id', 'fila_excel', 'organizacion_id', 'datos_originales', ...CAMPOS];
      const valores = [importacionId, fila, datos.organizacionId, original, ...CAMPOS.map((c) => datos.equipo[c])];
      const placeholders = valores.map((_, i) => `$${i + 1}${i === 3 ? '::jsonb' : ''}`);
      const { rows } = await client.query(
        `insert into radar.registros_gps (${columnas.join(', ')})
         values (${placeholders.join(', ')}) returning id, ${CAMPOS.join(', ')}`,
        valores,
      );
      await client.query(
        `insert into radar.historial_equipos
           (registro_id, usuario_id, usuario_email, accion, anterior, nuevo)
         values ($1, $2, $3, 'alta', null, $4::jsonb)`,
        [rows[0].id, req.usuario.id, req.usuario.email, JSON.stringify(rows[0])],
      );
      await client.query(
        'update radar.importaciones set filas_leidas = filas_leidas + 1, filas_importadas = filas_importadas + 1 where id = $1',
        [importacionId],
      );
      return { id: rows[0].id, duplicados };
    });
    res.status(201).json(resultado);
  } catch (error) {
    responderError(res, error);
  }
});

router.put('/equipos/:id', ROLES_ESCRITURA, async (req, res) => {
  if (!/^\d{1,12}$/.test(req.params.id)) return res.status(400).json({ error: 'Identificador no válido' });
  try {
    const version = req.body?.version;
    if (typeof version !== 'string' || !/^\d{1,12}$/.test(version)) {
      throw Object.assign(new Error('Falta la versión del equipo. Vuelve a abrirlo antes de guardar.'), { status: 400 });
    }
    const pedidos = validarCambios(req.body);
    const confirmar = req.body?.confirmar_duplicado === true;
    const resultado = await transaccion(req.db, async (client) => {
      const actual = await client.query(
        `select xmin::text as version, ${CAMPOS_EDITABLES.map((c) => (c.startsWith('fecha_') ? `${c}::text as ${c}` : c)).join(', ')}
         from radar.registros_gps where id = $1 for update`,
        [req.params.id],
      );
      if (!actual.rows.length) throw Object.assign(new Error('No existe ese equipo'), { status: 404 });
      const { version: versionActual, ...anterior } = actual.rows[0];
      if (versionActual !== version) {
        throw Object.assign(new Error('Alguien más modificó este equipo mientras lo editabas. Se recargaron los datos actuales; revisa y vuelve a aplicar tus cambios.'), {
          status: 409,
          detalles: { conflicto_version: true },
        });
      }
      const cambios = Object.fromEntries(Object.entries(pedidos).filter(([c, v]) => v !== anterior[c]));
      if (!Object.keys(cambios).length) return { id: Number(req.params.id), sin_cambios: true, duplicados: [], version: versionActual };
      // El IMEI solo se valida con Luhn si se está cambiando: los antiguos mal digitados no bloquean otras ediciones.
      let duplicados = [];
      if (cambios.imei !== undefined) {
        exigirImeiValido(cambios.imei);
        duplicados = await comprobarDuplicados(client, cambios.imei, req.params.id, confirmar);
      }
      const campos = Object.keys(cambios);
      const set = campos.map((campo, i) => `${campo} = $${i + 1}`).join(', ');
      const { rows } = await client.query(
        `update radar.registros_gps set ${set}
         where id = $${campos.length + 1}
         returning id, xmin::text as version`,
        [...campos.map((c) => cambios[c]), req.params.id],
      );
      await client.query(
        `insert into radar.historial_equipos
           (registro_id, usuario_id, usuario_email, accion, anterior, nuevo)
         values ($1, $2, $3, 'edicion', $4::jsonb, $5::jsonb)`,
        [
          req.params.id, req.usuario.id, req.usuario.email,
          JSON.stringify(Object.fromEntries(campos.map((c) => [c, anterior[c]]))),
          JSON.stringify(cambios),
        ],
      );
      return { id: rows[0].id, duplicados, version: rows[0].version };
    });
    res.json(resultado);
  } catch (error) {
    responderError(res, error);
  }
});

module.exports = router;
