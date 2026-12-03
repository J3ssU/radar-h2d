const { Pool } = require('pg');

// Conexión a Supabase (PostgreSQL). DATABASE_URL viene del archivo .env.
// Debe usar el rol `radar_app` (no `postgres`): así las reglas RLS de la base se aplican a cada usuario.
const pool = new Pool({
  connectionString: process.env.DATABASE_URL,
  ssl: { rejectUnauthorized: false }, // Supabase exige SSL
});

// Las políticas RLS leen el usuario desde request.jwt.claims; se fija solo dentro de la transacción (is_local = true).
const claims = (usuario) =>
  JSON.stringify({ sub: usuario.id, email: usuario.email, role: 'authenticated' });
const FIJAR = 'select set_config($1, $2, true)';

// Devuelve algo con la misma forma que un pool (query y connect), pero ejecutando todo como `usuario`.
function conUsuario(usuario) {
  const json = claims(usuario);
  return {
    async query(sql, params) {
      const client = await pool.connect();
      try {
        await client.query('BEGIN');
        await client.query(FIJAR, ['request.jwt.claims', json]);
        const r = await client.query(sql, params);
        await client.query('COMMIT');
        return r;
      } catch (e) {
        await client.query('ROLLBACK').catch(() => {});
        throw e;
      } finally {
        client.release();
      }
    },
    // Para quien maneja su propia transacción: tras su BEGIN se fija el usuario automáticamente.
    async connect() {
      const client = await pool.connect();
      return {
        async query(sql, params) {
          const r = await client.query(sql, params);
          if (sql === 'BEGIN') await client.query(FIJAR, ['request.jwt.claims', json]);
          return r;
        },
        release: () => client.release(),
      };
    },
  };
}

module.exports = pool;
module.exports.conUsuario = conUsuario;
