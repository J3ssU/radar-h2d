// Reglas del IMEI: 15 dígitos y dígito de control (algoritmo de Luhn).
function luhnValido(imei) {
  if (!/^\d{15}$/.test(imei)) return false;
  let suma = 0;
  for (let i = 0; i < 15; i += 1) {
    let d = Number(imei[14 - i]);
    if (i % 2 === 1) {
      d *= 2;
      if (d > 9) d -= 9;
    }
    suma += d;
  }
  return suma % 10 === 0;
}

// Devuelve los 15 dígitos (quitando espacios y guiones) o null si el formato no es válido.
function normalizarImei(valor) {
  if (typeof valor !== 'string' || !/^[\d\s-]+$/.test(valor)) return null;
  const imei = valor.replace(/[\s-]/g, '');
  return /^\d{15}$/.test(imei) ? imei : null;
}

// 15 dígitos + Luhn + no todos iguales (000000000000000 pasa Luhn pero no es un IMEI real).
function imeiValido(valor) {
  const imei = normalizarImei(valor);
  return !!imei && luhnValido(imei) && !/^(\d)\1{14}$/.test(imei);
}

// Busca en un texto leído por la cámara una tira de exactamente 15 dígitos con IMEI válido.
function extraerImei(texto) {
  for (const tira of String(texto || '').match(/\d+/g) || []) {
    if (tira.length === 15 && imeiValido(tira)) return tira;
  }
  return null;
}

module.exports = { luhnValido, normalizarImei, imeiValido, extraerImei };
