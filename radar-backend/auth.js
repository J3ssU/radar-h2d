const { conUsuario } = require('./db');

// Supabase Auth se consulta por HTTP: el backend no guarda contraseñas ni firma tokens.
const url = () => (process.env.SUPABASE_URL || '').replace(/\/$/, '');
const apikey = () => process.env.SUPABASE_PUBLISHABLE_KEY || '';

const fallo = (status, message) => Object.assign(new Error(message), { status });

async function pedirSupabase(ruta, opciones) {
  if (!url() || !apikey()) throw fallo(500, 'Falta configurar SUPABASE_URL y SUPABASE_PUBLISHABLE_KEY en el backend');
  let r;
  try {
    r = await fetch(`${url()}/auth/v1${ruta}`, {
      ...opciones,
      headers: { apikey: apikey(), 'Content-Type': 'application/json', ...opciones.headers },
    });
  } catch {
    throw fallo(502, 'No se pudo contactar con el servicio de autenticación');
  }
  const datos = await r.json().catch(() => ({}));
  return { ok: r.ok, status: r.status, datos };
}

// Solo se devuelve lo que necesita el navegador; el resto de la respuesta de Supabase se descarta.
const sesion = (d) => ({
  access_token: d.access_token,
  refresh_token: d.refresh_token,
  expires_at: d.expires_at,
  email: d.user?.email,
});

async function iniciarSesion(email, password) {
  if (typeof email !== 'string' || typeof password !== 'string' || !email.trim() || !password || password.length > 200)
    throw fallo(400, 'Escribe tu correo y contraseña');
  const r = await pedirSupabase('/token?grant_type=password', {
    method: 'POST',
    body: JSON.stringify({ email: email.trim(), password }),
  });
  if (!r.ok) throw fallo(r.status === 400 || r.status === 401 ? 401 : 502, 'Correo o contraseña incorrectos');
  return sesion(r.datos);
}

async function renovarSesion(refreshToken) {
  if (typeof refreshToken !== 'string' || !refreshToken || refreshToken.length > 500) throw fallo(401, 'Sesión caducada');
  const r = await pedirSupabase('/token?grant_type=refresh_token', {
    method: 'POST',
    body: JSON.stringify({ refresh_token: refreshToken }),
  });
  if (!r.ok) throw fallo(401, 'Sesión caducada');
  return sesion(r.datos);
}

// Un token ya validado se recuerda unos segundos para no consultar a Supabase en cada petición.
const cache = new Map();
const VIDA_CACHE_MS = 30_000;

async function usuarioDelToken(token) {
  const hit = cache.get(token);
  if (hit && hit.hasta > Date.now()) return hit.usuario;
  const r = await pedirSupabase('/user', { method: 'GET', headers: { Authorization: `Bearer ${token}` } });
  if (!r.ok || !r.datos?.id || !r.datos?.email) throw fallo(401, 'Sesión no válida o caducada');
  const usuario = { id: r.datos.id, email: String(r.datos.email).toLowerCase() };
  if (cache.size > 500) cache.clear();
  cache.set(token, { usuario, hasta: Date.now() + VIDA_CACHE_MS });
  return usuario;
}

// Exige sesión, deja el usuario y su rol en la petición y entrega una conexión que aplica las reglas RLS de ese usuario.
async function exigirSesion(req, res, next) {
  try {
    const m = /^Bearer (\S{20,4000})$/.exec(req.headers.authorization || '');
    if (!m) throw fallo(401, 'Inicia sesión para continuar');
    req.usuario = await usuarioDelToken(m[1]);
    req.db = conUsuario(req.usuario);
    const { rows } = await req.db.query('select radar.rol_actual() as rol');
    req.rol = rows[0]?.rol || null;
    if (!req.rol) throw fallo(403, 'Tu cuenta no tiene acceso al sistema. Pide a un administrador que te lo asigne.');
    next();
  } catch (e) {
    if (e.status) return res.status(e.status).json({ error: e.message });
    console.error('Error de autenticación:', e.message);
    res.status(500).json({ error: 'No se pudo verificar tu sesión' });
  }
}

const exigirRol = (...roles) => (req, res, next) =>
  roles.includes(req.rol) ? next() : res.status(403).json({ error: 'Tu rol no permite esta acción' });

module.exports = { iniciarSesion, renovarSesion, exigirSesion, exigirRol, usuarioDelToken, fallo, _cache: cache };
