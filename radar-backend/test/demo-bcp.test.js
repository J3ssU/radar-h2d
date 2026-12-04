const { test } = require('node:test')
const assert = require('node:assert/strict')
const express = require('express')
const pagos = require('../routes/pagos')
const pendiente = { codigo: 'QR-1-BOB-UNIVERSIDAD', monto_bs: '1.00', moneda: 'BOB', estado: 'PENDIENTE', renovado_hasta: null }
const bodyValido = { codigo_transaccion: ' BCP-PRUEBA-1234 ', comprobado_en_bcp: true }
async function pedir({ rol='admin', method='POST', body=bodyValido, fila=pendiente, fallo, falloLectura=false }={}) {
  const llamadas=[]
  let confirmado=false, liberado=false
  const query=async(sql,params)=>{
    llamadas.push({sql,params})
    if (sql.includes('confirmar_manual_demo_qr_bcp')) {
      if(fallo) throw Object.assign(new Error('detalle secreto'),{code:fallo})
      confirmado=true
      return {rows:[{id:'uuid-demo'}]}
    }
    if (sql.startsWith('SELECT codigo')) {
      if(confirmado && falloLectura) throw Error('lectura fallida')
      return {rows:fila?[confirmado?{...fila,estado:'RENOVADO_DEMO',renovado_hasta:'2027-12-04'}:fila]:[]}
    }
    return {rows:[]}
  }
  const app=express(); app.use(express.json())
  app.use((req,_res,next)=>{req.rol=rol;req.db={query,connect:async()=>({query,release(){liberado=true}})};next()})
  app.use('/pagos',pagos)
  const server=app.listen(0,'127.0.0.1')
  await new Promise(resolve=>server.once('listening',resolve))
  try {
    const r=await fetch('http://127.0.0.1:'+server.address().port+'/pagos/demo-bs1'+(method==='POST'?'/confirmar':''),{method,headers:{'Content-Type':'application/json'},body:method==='POST'?JSON.stringify(body):undefined})
    return {status:r.status,body:await r.json(),llamadas,liberado}
  } finally {await new Promise(resolve=>server.close(resolve))}
}
test('demo BCP: admin y cobrador leen el registro aislado parametrizado',async()=>{
  for(const rol of ['admin','cobrador']) {
    const r=await pedir({rol,method:'GET'})
    assert.equal(r.status,200);assert.equal(r.body.demo.estado,'PENDIENTE')
    assert.deepEqual(r.llamadas[0].params,['QR-1-BOB-UNIVERSIDAD'])
  }
})
test('demo BCP: rechaza lector y rol ausente sin SQL',async()=>{
  for(const rol of ['lector',null]){const r=await pedir({rol,method:'GET'});assert.equal(r.status,403);assert.equal(r.llamadas.length,0)}
})
test('demo BCP: cobrador no puede confirmar',async()=>{
  const r=await pedir({rol:'cobrador'});assert.equal(r.status,403);assert.equal(r.llamadas.length,0)
})
test('demo BCP: exige aceptación booleana y referencia válida',async()=>{
  for(const body of [{...bodyValido,comprobado_en_bcp:false},{...bodyValido,comprobado_en_bcp:'true'},{...bodyValido,codigo_transaccion:'abc'},{...bodyValido,codigo_transaccion:'x'.repeat(101)},{...bodyValido,codigo_transaccion:'ABC\nDEF'},{}]) {
    const r=await pedir({body});assert.equal(r.status,400);assert.equal(r.llamadas.length,0)
  }
})
test('demo BCP: confirmación simulada usa función y recarga fecha desde SQL, sin contratos reales',async()=>{
  const r=await pedir({body:{...bodyValido,registro_id:7,monto_bs:999,renovado_hasta:'2099-01-01'}})
  assert.equal(r.status,200);assert.equal(r.body.demo.estado,'RENOVADO_DEMO');assert.equal(r.body.demo.renovado_hasta,'2027-12-04')
  assert.deepEqual(r.llamadas.find(x=>x.sql.includes('confirmar_manual')).params,['BCP-PRUEBA-1234',true])
  assert.ok(!r.llamadas[1].sql.includes('FOR UPDATE'));assert.equal(r.llamadas.at(-1).sql,'COMMIT');assert.ok(r.liberado)
  assert.ok(r.llamadas.every(x=>!x.sql.includes('registros_gps')&&!x.sql.includes('bcp_ordenes_anuales')))
})
test('demo BCP: impide repetir pago o confirmar otro importe/moneda, y revierte',async()=>{
  for(const fila of [null,{...pendiente,estado:'RENOVADO_DEMO'},{...pendiente,monto_bs:'20.00'},{...pendiente,moneda:'USD'}]) {
    const r=await pedir({fila});assert.equal(r.status,409);assert.equal(r.llamadas.at(-1).sql,'ROLLBACK')
    assert.ok(!r.llamadas.some(x=>x.sql.includes('confirmar_manual')));assert.ok(r.liberado)
  }
})
test('demo BCP: error de función hace rollback sin revelar detalles',async()=>{
  for(const fallo of ['42501','P0001','XX000']) {
    const r=await pedir({fallo});assert.equal(r.status,fallo==='42501'?403:fallo==='P0001'?409:500)
    assert.equal(r.llamadas.at(-1).sql,'ROLLBACK');assert.ok(!JSON.stringify(r.body).includes('secreto'));assert.ok(r.liberado)
  }
})
test('demo BCP: fallo de relectura revierte la confirmación',async()=>{
  const r=await pedir({falloLectura:true});assert.equal(r.status,500);assert.equal(r.llamadas.at(-1).sql,'ROLLBACK')
  assert.ok(!r.llamadas.some(x=>x.sql==='COMMIT'))
})
test('demo BCP: lectura inexistente responde 404',async()=>{
  assert.equal((await pedir({fila:null,method:'GET'})).status,404)
})
