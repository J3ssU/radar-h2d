import { computed, ref } from 'vue'
import { RAIZ_API } from '@/utils/config'

const CLAVE = 'radar-sesion'

function leer() {
  try {
    return JSON.parse(localStorage.getItem(CLAVE)) || null
  } catch {
    return null
  }
}
function guardar(s) {
  try {
    if (s) localStorage.setItem(CLAVE, JSON.stringify(s))
    else localStorage.removeItem(CLAVE)
  } catch {
    // sin almacenamiento: la sesión dura hasta recargar la página
  }
}

// { access_token, refresh_token, expires_at, email, rol }
export const sesion = ref(leer())
export const haySesionActiva = computed(() => !!sesion.value?.access_token)
export const rol = computed(() => sesion.value?.rol || null)
export const puedeRenovar = computed(() => ['admin', 'cobrador'].includes(rol.value))
export const esAdmin = computed(() => rol.value === 'admin')

function fijar(s) {
  sesion.value = s
  guardar(s)
}

export function cerrarSesion() {
  fijar(null)
}

async function pedir(ruta, opciones = {}) {
  const r = await fetch(`${RAIZ_API}${ruta}`, {
    ...opciones,
    headers: { 'Content-Type': 'application/json', ...opciones.headers },
  })
  const cuerpo = await r.json().catch(() => ({}))
  if (!r.ok)
    throw Object.assign(new Error(cuerpo.error || `El servidor respondió ${r.status}`), {
      status: r.status,
    })
  return cuerpo
}

async function cargarPerfil(s) {
  const perfil = await pedir('/auth/me', { headers: { Authorization: `Bearer ${s.access_token}` } })
  return { ...s, email: perfil.email, rol: perfil.rol }
}

export async function iniciarSesion(email, password) {
  const s = await pedir('/auth/login', {
    method: 'POST',
    body: JSON.stringify({ email, password }),
  })
  fijar(await cargarPerfil(s))
}

// Pide un token nuevo con el refresh_token. Devuelve false si la sesión ya no es recuperable.
let renovando = null
export function renovarToken() {
  if (!sesion.value?.refresh_token) return Promise.resolve(false)
  renovando ??= pedir('/auth/refresh', {
    method: 'POST',
    body: JSON.stringify({ refresh_token: sesion.value.refresh_token }),
  })
    .then((s) => {
      fijar({ ...sesion.value, ...s })
      return true
    })
    .catch(() => {
      cerrarSesion()
      return false
    })
    .finally(() => {
      renovando = null
    })
  return renovando
}

// Comprueba al abrir la app que la sesión guardada sigue valiendo y actualiza el rol.
export async function verificarSesion() {
  if (!haySesionActiva.value) return false
  try {
    fijar(await cargarPerfil(sesion.value))
    return true
  } catch (e) {
    if (e.status === 401 && (await renovarToken())) {
      try {
        fijar(await cargarPerfil(sesion.value))
        return true
      } catch {
        // cae al cierre de sesión
      }
    }
    if (e.status === 403 || e.status === 401) cerrarSesion()
    return haySesionActiva.value
  }
}
