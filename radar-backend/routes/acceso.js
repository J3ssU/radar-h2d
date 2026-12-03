const express = require('express');
const { iniciarSesion, renovarSesion, exigirSesion, exigirRol } = require('../auth');

// /api/auth: inicio de sesión (público) y datos de quien está conectado
const auth = express.Router();

const responder = (res, e) => {
  if (e.status) return res.status(e.status).json({ error: e.message });
  console.error(e);
  res.status(500).json({ error: 'No se pudo completar la operación' });
};

auth.post('/login', async (req, res) => {
  try {
    res.json(await iniciarSesion(req.body?.email, req.body?.password));
  } catch (e) {
    responder(res, e);
  }
});

auth.post('/refresh', async (req, res) => {
  try {
    res.json(await renovarSesion(req.body?.refresh_token));
  } catch (e) {
    responder(res, e);
  }
});

auth.get('/me', exigirSesion, (req, res) => res.json({ email: req.usuario.email, rol: req.rol }));

// /api/usuarios: solo administradores. La base valida de nuevo con RLS y con radar.asignar_acceso.
const usuarios = express.Router();
usuarios.use(exigirSesion, exigirRol('admin'));

usuarios.get('/', async (req, res) => {
  try {
    const { rows } = await req.db.query(
      'select user_id, email, rol, activo, actualizado_en from radar.usuarios order by email'
    );
    res.json({ usuarios: rows });
  } catch (e) {
    responder(res, e);
  }
});

usuarios.post('/acceso', async (req, res) => {
  const { email, rol, activo } = req.body || {};
  if (typeof email !== 'string' || !email.trim() || email.length > 200 || typeof activo !== 'boolean')
    return res.status(400).json({ error: 'Datos no válidos' });
  try {
    await req.db.query('select radar.asignar_acceso($1, $2, $3)', [email, rol, activo]);
    res.status(204).end();
  } catch (e) {
    // Los errores 42501 y 22023 de asignar_acceso traen mensajes pensados para mostrarse.
    if (e.code === '42501' || e.code === '22023') return res.status(400).json({ error: e.message });
    responder(res, e);
  }
});

module.exports = { auth, usuarios };
