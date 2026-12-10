// URL de la API. Orden: QCLI_API_URL del .env > mismo origen si se abre por un túnel > localhost.
const ENTORNO = import.meta.env.QCLI_API_URL
const LOCAL = ['localhost', '127.0.0.1'].includes(globalThis.location?.hostname)

export const RAIZ_API = ENTORNO || (LOCAL || !globalThis.location ? 'http://localhost:3000/api' : `${globalThis.location.origin}/api`)
