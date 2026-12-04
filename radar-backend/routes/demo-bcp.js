'use strict'

const router = require('express').Router()
const { exigirRol } = require('../auth')
const CODIGO = 'QR-1-BOB-UNIVERSIDAD'
const CONSULTA = `SELECT codigo, nombre_cliente, imei_demo, monto_bs, moneda, concepto,
  periodo, estado, confirmado_mediante, codigo_transaccion_bcp, confirmado_en,
  renovado_hasta::text AS renovado_hasta
  FROM radar.demo_qr_bcp_universidad WHERE codigo=$1`

function errorDemo(res, err) {
  if (err.code === '42501') return res.status(403).json({ error: 'Solo un administrador puede confirmar la demostración.' })
  if (err.code === 'P0001') return res.status(409).json({ error: 'La prueba ya fue confirmada o no está disponible. Actualiza su estado.' })
  console.error('Error demo BCP:', err.code || 'error')
  return res.status(500).json({ error: 'No se pudo completar la operación. Actualiza el estado antes de volver a confirmar.' })
}

router.use((_req, res, next) => { res.set('Cache-Control', 'no-store'); next() })
router.get('/', async (req, res) => {
  try {
    const { rows } = await req.db.query(CONSULTA, [CODIGO])
    if (!rows.length) return res.status(404).json({ error: 'No se encontró el registro de demostración.' })
    return res.json({ demo: rows[0] })
  } catch (err) { return errorDemo(res, err) }
})

router.post('/confirmar', exigirRol('admin'), async (req, res) => {
  const referencia = req.body?.codigo_transaccion
  if (req.body?.comprobado_en_bcp !== true || typeof referencia !== 'string' ||
      referencia.trim().length < 4 || referencia.trim().length > 100 || /[\x00-\x1f\x7f]/.test(referencia)) {
    return res.status(400).json({ error: 'Introduce la referencia BCP (4 a 100 caracteres) y confirma que comprobaste el abono de Bs 1 en tu banca.' })
  }
  let client
  try {
    client = await req.db.connect()
    await client.query('BEGIN')
    // radar_app solo tiene SELECT. La función existente serializa confirmaciones
    // con UPDATE ... WHERE estado='PENDIENTE'; una segunda llamada falla.
    // El monto Bs 1 y la moneda BOB también están fijados por CHECK en la tabla.
    const { rows } = await client.query(CONSULTA, [CODIGO])
    const demo = rows[0]
    if (!demo || demo.estado !== 'PENDIENTE' || Number(demo.monto_bs) !== 1 || demo.moneda !== 'BOB') {
      await client.query('ROLLBACK')
      return res.status(409).json({ error: 'La demostración ya fue confirmada o no corresponde a Bs 1 BOB. Actualiza su estado.' })
    }
    await client.query('SELECT radar.confirmar_manual_demo_qr_bcp($1::text,$2::boolean) AS id', [referencia.trim(), true])
    const resultado = await client.query(CONSULTA, [CODIGO])
    await client.query('COMMIT')
    return res.json({ demo: resultado.rows[0], aviso: 'Verificación manual registrada en la demostración. No es una confirmación automática de BCP.' })
  } catch (err) {
    if (client) await client.query('ROLLBACK').catch(() => {})
    return errorDemo(res, err)
  } finally { if (client) client.release() }
})

module.exports = router
