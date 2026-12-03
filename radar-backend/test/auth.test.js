const { test, beforeEach } = require('node:test');
const assert = require('node:assert/strict');

process.env.SUPABASE_URL = 'https://demo.supabase.co';
process.env.SUPABASE_PUBLISHABLE_KEY = 'sb_publishable_demo';
const auth = require('../auth');
const pool = require('../db');

const TOKEN = 'a'.repeat(40);
let llamadasFetch;
function fetchFalso(respuestas) {
  llamadasFetch = [];
  globalThis.fetch = async (url, op) => {
    llamadasFetch.push({ url, op });
    const r = respuestas(url, op);
    return { ok: r.status < 400, status: r.status, json: async () => r.cuerpo ?? {} };
  };
}
function resFalsa() {
  return { codigo: 200, cuerpo: null, status(c) { this.codigo = c; return this; }, json(b) { this.cuerpo = b; return this; } };
}
// Conexión de base falsa: devuelve el rol que se indique y registra lo ejecutado
function baseFalsa(rol) {
  const sqls = [];
  pool.connect = async () => ({
    async query(sql, params) {
      sqls.push({ sql, params });
      return { rows: sql.includes('rol_actual') ? [{ rol }] : [] };
    },
    release() {},
  });
  return sqls;
}
beforeEach(() => auth._cache.clear());

test('login devuelve solo los datos de sesión necesarios', async () => {
  fetchFalso(() => ({ status: 200, cuerpo: { access_token: 't', refresh_token: 'r', expires_at: 9, user: { email: 'a@b.c', id: 'x', secreto: 1 }, otro: 1 } }));
  assert.deepEqual(await auth.iniciarSesion(' a@b.c ', 'clave'), { access_token: 't', refresh_token: 'r', expires_at: 9, email: 'a@b.c' });
  assert.match(llamadasFetch[0].url, /\/auth\/v1\/token\?grant_type=password$/);
  assert.equal(llamadasFetch[0].op.headers.apikey, 'sb_publishable_demo');
});
test('login con datos incorrectos da 401 sin revelar el motivo', async () => {
  fetchFalso(() => ({ status: 400, cuerpo: { msg: 'Invalid login credentials' } }));
  await assert.rejects(auth.iniciarSesion('a@b.c', 'mala'), { status: 401, message: 'Correo o contraseña incorrectos' });
  await assert.rejects(auth.iniciarSesion('', 'x'), { status: 400 });
});
test('rechaza peticiones sin token o con token mal formado', async () => {
  for (const cabecera of [undefined, 'Basic abc', 'Bearer corto', `Bearer ${TOKEN} extra`]) {
    const res = resFalsa();
    let siguio = false;
    await auth.exigirSesion({ headers: { authorization: cabecera } }, res, () => (siguio = true));
    assert.equal(res.codigo, 401);
    assert.equal(siguio, false);
  }
});
test('token que Supabase rechaza da 401', async () => {
  fetchFalso(() => ({ status: 401, cuerpo: {} }));
  const res = resFalsa();
  await auth.exigirSesion({ headers: { authorization: `Bearer ${TOKEN}` } }, res, () => assert.fail());
  assert.equal(res.codigo, 401);
});
test('usuario válido con rol: continúa y la base recibe sus claims solo dentro de la transacción', async () => {
  fetchFalso(() => ({ status: 200, cuerpo: { id: 'u-1', email: 'Cobro@Radar.Test' } }));
  const sqls = baseFalsa('cobrador');
  const req = { headers: { authorization: `Bearer ${TOKEN}` } };
  let siguio = false;
  await auth.exigirSesion(req, resFalsa(), () => (siguio = true));
  assert.equal(siguio, true);
  assert.equal(req.rol, 'cobrador');
  assert.deepEqual(req.usuario, { id: 'u-1', email: 'cobro@radar.test' });
  const fijar = sqls.find((x) => x.sql.includes('set_config'));
  assert.equal(fijar.sql.includes('true)'), true);
  assert.deepEqual(JSON.parse(fijar.params[1]), { sub: 'u-1', email: 'cobro@radar.test', role: 'authenticated' });
  assert.deepEqual(sqls.map((x) => x.sql).filter((x) => /^(BEGIN|COMMIT)$/.test(x)), ['BEGIN', 'COMMIT']);
});
test('cuenta sin rol asignado (o desactivada) recibe 403', async () => {
  fetchFalso(() => ({ status: 200, cuerpo: { id: 'u-2', email: 'nuevo@radar.test' } }));
  baseFalsa(null);
  const res = resFalsa();
  await auth.exigirSesion({ headers: { authorization: `Bearer ${TOKEN}` } }, res, () => assert.fail());
  assert.equal(res.codigo, 403);
});
test('exigirRol deja pasar solo a los roles indicados', () => {
  const paso = (rol) => { let ok = false; const res = resFalsa(); auth.exigirRol('admin', 'cobrador')({ rol }, res, () => (ok = true)); return { ok, codigo: res.codigo }; };
  assert.equal(paso('admin').ok, true);
  assert.equal(paso('cobrador').ok, true);
  assert.deepEqual(paso('lector'), { ok: false, codigo: 403 });
});
test('un fallo de la base al revisar el rol se responde como error 500 genérico', async () => {
  fetchFalso(() => ({ status: 200, cuerpo: { id: 'u-3', email: 'x@radar.test' } }));
  pool.connect = async () => { throw new Error('detalle interno'); };
  const res = resFalsa();
  await auth.exigirSesion({ headers: { authorization: `Bearer ${TOKEN}` } }, res, () => assert.fail());
  assert.equal(res.codigo, 500);
  assert.doesNotMatch(JSON.stringify(res.cuerpo), /detalle interno/);
});
