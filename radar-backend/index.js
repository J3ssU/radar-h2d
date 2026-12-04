require('dotenv').config();
const express = require('express');
const cors = require('cors');
const pool = require('./db');
const { exigirSesion } = require('./auth');
const { auth, usuarios } = require('./routes/acceso');

const app = express();
const port = process.env.PORT || 3000;

app.use(
  cors({
    origin: (origin, callback) => {
      // La app solo se sirve desde localhost para la presentación local.
      if (!origin || origin === 'http://localhost:9200') return callback(null, true);
      return callback(new Error(`Origen no permitido por CORS: ${origin}`));
    },
  }),
);
app.use(express.json());

// Rutas
app.use('/api/auth', auth);
app.use('/api/usuarios', usuarios);
app.use('/api/inventario', exigirSesion, require('./routes/inventario'));
app.use('/api/dashboard', exigirSesion, require('./routes/dashboard'));
app.use('/api/pagos', exigirSesion, require('./routes/pagos'));

// Ruta de prueba
app.get('/', (req, res) => {
  res.send('API del Sistema Radar funcionando y conectada');
});

// Probar la conexión a Supabase
pool
  .query('select 1')
  .then(() => console.log('Conexión exitosa a Supabase'))
  .catch((err) => console.error('No se pudo conectar a Supabase:', err.message));

// Iniciar servidor
app.listen(port, '127.0.0.1', () => {
  console.log(`Servidor corriendo en http://localhost:${port}`);
});
