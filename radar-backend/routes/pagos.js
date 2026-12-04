'use strict'

// Borradores de cobranza anual: NO genera un QR bancario ni confirma pagos.
// Requiere sesión y privilegios admin/cobrador. RLS del usuario permanece activo.
const express = require('express')
const { exigirRol } = require('../auth')
const router = express.Router()
router.use(exigirRol('admin', 'cobrador'))
router.use('/demo-bs1', require('./demo-bcp'))

function errorSeguro(res, err) {
  if (err.code === '23505') return res.status(409).json({ error: 'Ya existe una orden activa para el contrato y periodo.' })
  if (err.code === '42501') return res.status(403).json({ error: 'No tienes permiso para generar esta solicitud.' })
  if (err.code === 'P0001' || err.code === '22023') return res.status(422).json({ error: 'El contrato no es elegible para este periodo.' })
  console.error('Error módulo pagos anuales:', err.code || 'error')
  return res.status(500).json({ error: 'No se pudo completar la operación.' })
}

router.get('/estado', (_req, res) => res.json({ modo: 'PRUEBAS', escritura_habilitada: process.env.BCP_BORRADORES_HABILITADOS === 'true', pagos_reales_habilitados: false }))

router.get('/candidatos', async (req, res) => {
  const periodo = Number(req.query.periodo || 2026)
  if (![2026, 2027].includes(periodo)) return res.status(400).json({ error: 'Periodo no válido.' })
  try {
    const [total, listado] = await Promise.all([
      req.db.query(
        'SELECT count(*)::int AS n FROM radar.v_bcp_candidatos_anuales WHERE periodo=$1',
        [periodo]
      ),
      req.db.query(
        `SELECT registro_id, nombre_cliente, imei, periodo, monto_anual_bs,
                fecha_fin_contrato, estado_contrato, estado_renovacion_original
         FROM radar.v_bcp_candidatos_anuales WHERE periodo=$1
         ORDER BY fecha_fin_contrato NULLS LAST, registro_id
         LIMIT 50`,
        [periodo]
      ),
    ])
    return res.json({ total: total.rows[0]?.n ?? 0, rows: listado.rows, modo: 'PRUEBAS' })
  } catch (e) { return errorSeguro(res, e) }
})

router.get('/ordenes', async (req, res) => {
  try {
    const { rows } = await req.db.query(
      `SELECT id, registro_id, nombre_cliente, periodo, monto_bs, moneda,
              referencia, estado, modo, creado_en
       FROM radar.v_bcp_panel_anual
       ORDER BY creado_en DESC LIMIT 50`
    )
    return res.json({ rows })
  } catch (e) { return errorSeguro(res, e) }
})

router.post('/borradores', async (req, res) => {
  // Requiere autorización explícita antes de habilitar escrituras en Supabase.
  if (process.env.BCP_BORRADORES_HABILITADOS !== 'true') return res.status(403).json({ error: 'Los borradores están en solo lectura. Su creación requiere autorización.' })
  const registroId = String(req.body?.registro_id ?? '')
  const periodo = Number(req.body?.periodo)
  if (!/^[1-9]\d{0,12}$/.test(registroId) || ![2026, 2027].includes(periodo)) {
    return res.status(400).json({ error: 'Registro o periodo no válido.' })
  }
  try {
    const { rows: candidatos } = await req.db.query('SELECT registro_id FROM radar.v_bcp_candidatos_anuales WHERE registro_id=$1::bigint AND periodo=$2::smallint', [registroId, periodo])
    if (!candidatos.length) return res.status(422).json({ error: 'El contrato no es elegible o ya tiene una orden activa.' })
    // La función SQL decide la elegibilidad y copia el importe DIRECTAMENTE
    // de registros_gps: el navegador no puede fijar o cambiar el monto.
    const { rows } = await req.db.query(
      'SELECT radar.crear_borrador_bcp_anual($1::bigint,$2::smallint) AS id',
      [registroId, periodo]
    )
    const { rows: orden } = await req.db.query(
      `SELECT id, registro_id, periodo, monto_bs, moneda, referencia, estado, modo
       FROM radar.bcp_ordenes_anuales WHERE id=$1::uuid`,
      [rows[0].id]
    )
    if (!orden.length) return res.status(500).json({ error: 'No se pudo leer el borrador.' })
    return res.status(201).json({ orden: orden[0], aviso: 'BORRADOR: sin QR ni cobro confirmado por BCP' })
  } catch (e) { return errorSeguro(res, e) }
})

module.exports = router
