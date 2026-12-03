import { cerrarSesion, renovarToken, sesion } from '@/utils/sesion'

export const RAIZ = (import.meta.env.VITE_API_URL || 'http://localhost:3000/api').replace(/\/$/, '')

// `modulo` es la parte de la ruta tras /api: 'dashboard' (por defecto), 'usuarios' o 'inventario'.
export function urlApi(ruta, params = {}, modulo = 'dashboard') {
  const url = new URL(`${RAIZ}/${modulo}${ruta}`)
  for (const [k, v] of Object.entries(params)) if (v) url.searchParams.set(k, v)
  return url
}

// Hace la petición con la sesión actual; si el token caducó lo renueva una vez y reintenta.
export async function fetchApi(url, opciones = {}) {
  const enviar = () =>
    fetch(url, {
      ...opciones,
      headers: { ...opciones.headers, Authorization: `Bearer ${sesion.value?.access_token || ''}` },
    })
  let r = await enviar()
  if (r.status === 401 && (await renovarToken())) r = await enviar()
  if (r.status === 401) {
    cerrarSesion()
    throw new Error('Tu sesión caducó. Vuelve a iniciar sesión.')
  }
  return r
}

async function leerRespuesta(r) {
  const cuerpo = r.status === 204 ? {} : await r.json().catch(() => ({}))
  if (!r.ok)
    throw Object.assign(new Error(cuerpo.error || `El servidor respondió ${r.status}`), {
      status: r.status,
      detalles: cuerpo,
    })
  return cuerpo
}

export async function get(ruta, params, modulo) {
  return leerRespuesta(await fetchApi(urlApi(ruta, params, modulo)))
}

export async function post(ruta, datos, modulo) {
  return leerRespuesta(
    await fetchApi(urlApi(ruta, {}, modulo), {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(datos),
    }),
  )
}

export async function put(ruta, datos, modulo) {
  return leerRespuesta(
    await fetchApi(urlApi(ruta, {}, modulo), {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(datos),
    }),
  )
}

// Descarga un CSV (necesita sesión, por eso no puede ser un simple enlace)
export async function descargar(ruta, params, nombre) {
  const r = await fetchApi(urlApi(ruta, params))
  if (!r.ok) throw new Error(`El servidor respondió ${r.status}`)
  const a = document.createElement('a')
  a.href = URL.createObjectURL(await r.blob())
  a.download = nombre
  document.body.appendChild(a)
  a.click()
  a.remove()
  setTimeout(() => URL.revokeObjectURL(a.href), 1000)
}
