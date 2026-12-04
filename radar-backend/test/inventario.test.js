const { test } = require('node:test');
const assert = require('node:assert/strict');
const express = require('express');
const { luhnValido, imeiValido, extraerImei } = require('../services/imei');

const VALIDO = '490154203237518';
const OTRO_VALIDO = '356938035643809';

test('Luhn acepta IMEI reales y rechaza un dígito cambiado', () => {
  assert.equal(luhnValido(VALIDO), true);
  assert.equal(luhnValido(OTRO_VALIDO), true);
  assert.equal(luhnValido('490154203237519'), false);
  assert.equal(luhnValido('49015420323751'), false);
});
test('imeiValido limpia espacios/guiones y rechaza repetidos o letras', () => {
  assert.equal(imeiValido('490154 20-3237518'), true);
  assert.equal(imeiValido('000000000000000'), false);
  assert.equal(imeiValido('49015420323751a'), false);
  assert.equal(imeiValido(null), false);
});
test('extraerImei toma solo una tira exacta de 15 dígitos válida', () => {
  assert.equal(extraerImei(`IMEI:${VALIDO}`), VALIDO);
  assert.equal(extraerImei(`${VALIDO}99`), null);
  assert.equal(extraerImei('123456789012345'), null);
  assert.equal(extraerImei(''), null);
});

// --- Rutas con base de datos simulada ---
const FILA = {
  version: '500', imei: VALIDO, sim: '111', operador: null, nombre_cliente: 'Ana', documento_cliente: null,
  telefono_1: null, telefono_2: null, modelo_gps: null, tipo_vehiculo: null, modelo_vehiculo: null,
  placa: 'ABC123', chasis: null, motor: null, sucursal: null, comercial: null, estado_gps: null, notas: null,
  fecha_entrega: null, fecha_activacion: null,
};
function montar({ fila = FILA, duplicados = [] } = {}) {
  const llamadas = [];
  const client = {
    async query(sql, params) {
      llamadas.push({ sql, params });
      if (/for update/.test(sql)) return { rows: fila ? [{ ...fila }] : [] };
      if (/regexp_replace/.test(sql)) return { rows: duplicados };
      if (/^\s*update/.test(sql)) return { rows: [{ id: 7, version: '501' }] };
      return { rows: [] };
    },
    release() {},
  };
  const app = express();
  app.use(express.json());
  app.use((req, _res, next) => {
    req.db = { connect: async () => client, query: client.query };
    req.usuario = { id: 'u1', email: 'cobro@radar.test', rol: 'admin' };
    next();
  });
  // exigirRol necesita sesión real; en el test se sustituye por un paso libre.
  require('../auth').exigirRol = () => (_q, _s, n) => n();
  delete require.cache[require.resolve('../routes/inventario')];
  app.use('/', require('../routes/inventario'));
  return { app, llamadas };
}
async function put(app, cuerpo) {
  const server = app.listen(0);
  try {
    const r = await fetch(`http://127.0.0.1:${server.address().port}/equipos/7`, {
      method: 'PUT', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(cuerpo),
    });
    return { status: r.status, cuerpo: await r.json() };
  } finally { server.close(); }
}

test('PUT exige la versión', async () => {
  const { app } = montar();
  assert.equal((await put(app, { placa: 'X' })).status, 400);
});
test('PUT con versión vieja devuelve 409 y no escribe', async () => {
  const { app, llamadas } = montar();
  const r = await put(app, { placa: 'X', version: '499' });
  assert.equal(r.status, 409);
  assert.equal(r.cuerpo.conflicto_version, true);
  assert.equal(llamadas.some((l) => /^\s*update/.test(l.sql)), false);
});
test('PUT actualiza solo lo que cambió y no borra campos omitidos', async () => {
  const { app, llamadas } = montar();
  const r = await put(app, { placa: 'NUEVA', nombre_cliente: 'Ana', version: '500' });
  assert.equal(r.status, 200);
  assert.equal(r.cuerpo.version, '501');
  const upd = llamadas.find((l) => /^\s*update/.test(l.sql));
  assert.match(upd.sql, /set placa = \$1\s+where/);
  assert.deepEqual(upd.params, ['NUEVA', '7']);
  const hist = llamadas.find((l) => /historial_equipos/.test(l.sql));
  assert.equal(hist.params[3], JSON.stringify({ placa: 'ABC123' }));
  assert.equal(hist.params[4], JSON.stringify({ placa: 'NUEVA' }));
});
test('PUT sin cambios reales no escribe ni deja historial', async () => {
  const { app, llamadas } = montar();
  const r = await put(app, { placa: 'ABC123', version: '500' });
  assert.equal(r.status, 200);
  assert.equal(r.cuerpo.sin_cambios, true);
  assert.equal(llamadas.some((l) => /^\s*(update|insert)/.test(l.sql)), false);
});
test('PUT rechaza un IMEI nuevo con dígito de control malo, pero deja editar otros campos si el IMEI antiguo es raro', async () => {
  let { app } = montar();
  assert.equal((await put(app, { imei: '490154203237519', version: '500' })).status, 400);
  ({ app } = montar({ fila: { ...FILA, imei: '123456789012345' } }));
  assert.equal((await put(app, { imei: '123456789012345', placa: 'Z', version: '500' })).status, 200);
});
test('PUT con IMEI nuevo ya existente pide confirmación (409 con duplicados)', async () => {
  const { app } = montar({ duplicados: [{ id: 9 }] });
  const r = await put(app, { imei: OTRO_VALIDO, version: '500' });
  assert.equal(r.status, 409);
  assert.equal(r.cuerpo.duplicados.length, 1);
});
