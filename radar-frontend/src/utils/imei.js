// Mismas reglas que el backend (radar-backend/services/imei.js): 15 dígitos + dígito de control (Luhn).
export function limpiarImei(valor) {
  return String(valor || '').replace(/[ -]/g, '')
}

export function luhnValido(imei) {
  if (!/^\d{15}$/.test(imei)) return false
  let suma = 0
  for (let i = 0; i < 15; i += 1) {
    let d = Number(imei[14 - i])
    if (i % 2 === 1) {
      d *= 2
      if (d > 9) d -= 9
    }
    suma += d
  }
  return suma % 10 === 0
}

export function imeiValido(valor) {
  const imei = limpiarImei(valor)
  return /^\d{15}$/.test(imei) && luhnValido(imei) && !/^(\d)\1{14}$/.test(imei)
}

// Del texto que lee la cámara toma solo una tira de exactamente 15 dígitos con IMEI válido.
export function extraerImei(texto) {
  for (const tira of String(texto || '').match(/\d+/g) || []) {
    if (tira.length === 15 && imeiValido(tira)) return tira
  }
  return null
}

export function mensajeImei(valor) {
  const imei = limpiarImei(valor)
  if (!/^\d{15}$/.test(imei)) return 'Debe tener 15 dígitos'
  return imeiValido(imei) || 'IMEI no válido: revisa los dígitos (el dígito de control no coincide)'
}
