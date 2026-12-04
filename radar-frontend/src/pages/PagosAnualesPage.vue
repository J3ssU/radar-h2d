<template>
  <q-page padding class="q-gutter-y-md">
    <div class="text-h5">RADAR H2D · Cobranza anual con BCP</div>
    <q-banner rounded class="bg-amber-1 text-brown-9">
      <b>Demostración universitaria.</b> BCP todavía NO está conectado por API. La consulta está
      habilitada; guardar borradores requiere autorización. No se emiten QR bancarios ni se
      confirman pagos automáticamente. La prueba aislada de Bs 1 permite registrar una verificación
      manual en Supabase. El QR personal se carga solo en este navegador.
    </q-banner>

    <DemoPagoBcp />

    <q-card flat bordered>
      <q-card-section class="row q-col-gutter-md items-center">
        <div class="col-12 col-sm-4">
          <q-select
            v-model="periodo"
            dense
            outlined
            label="Renovación anual"
            :options="periodos"
            @update:model-value="cargar"
          />
        </div>
        <div class="col-12 col-sm-8 text-grey-8">
          {{ total }} contratos candidatos para revisión · mostrando hasta 50
        </div>
      </q-card-section>
      <q-banner v-if="error" class="bg-negative text-white" rounded>{{ error }}</q-banner>
      <q-table
        :rows="filas"
        :columns="columnas"
        row-key="registro_id"
        flat
        :loading="cargando"
        :rows-per-page-options="[10, 25, 50]"
        no-data-label="No hay registros para este periodo"
        @row-click="seleccionar"
      />
    </q-card>

    <q-card v-if="seleccionado" flat bordered>
      <q-card-section class="q-gutter-y-sm">
        <div class="text-h6">Solicitud seleccionada</div>
        <div><b>Cliente:</b> {{ seleccionado.nombre_cliente || 'Sin nombre' }}</div>
        <div>
          <b>GPS:</b> {{ seleccionado.imei || 'Sin identificador' }} · Registro
          {{ seleccionado.registro_id }}
        </div>
        <div><b>Periodo:</b> {{ seleccionado.periodo }}</div>
        <div class="text-h5">
          Importe del contrato: Bs {{ dinero(seleccionado.monto_anual_bs) }}
        </div>
        <q-btn
          color="primary"
          :loading="guardando"
          :disable="!escrituraHabilitada"
          icon="receipt_long"
          label="Guardar borrador en Supabase"
          no-caps
          @click="crearBorrador"
        />
        <q-banner v-if="orden" rounded class="bg-blue-1 text-blue-10">
          <b>Referencia interna:</b> {{ orden.referencia }} · {{ orden.estado }} · {{ orden.modo }}.
          No es un código QR ni constancia de pago.
        </q-banner>
        <q-separator spaced />
        <div class="text-subtitle1">Mostrar mi QR personal del BCP</div>
        <q-file
          v-model="archivoQR"
          outlined
          clearable
          accept="image/*"
          label="Seleccionar imagen del QR BCP"
          @update:model-value="leerQR"
        />
        <q-img v-if="qrUrl" :src="qrUrl" fit="contain" style="max-width: 280px; height: 280px" />
        <div class="text-caption text-grey-8">
          El importe mostrado viene del contrato;
          <b>un QR personal estático no garantiza que incluya ese importe</b>. Si se hace una
          transferencia real, comprueba el importe y el abono en Banca Móvil BCP.
        </div>
        <q-btn
          outline
          no-caps
          icon="science"
          color="secondary"
          label="Simular pago para exposición (sin banco)"
          @click="simulado = true"
        />
        <q-banner v-if="simulado" rounded class="bg-green-1 text-green-10">
          <b>SIMULACIÓN ÚNICAMENTE:</b> el pago se ve como completado en esta pantalla. No se
          recibió dinero, no se renovó un contrato y no cambió ningún estado bancario ni de
          Supabase.
        </q-banner>
      </q-card-section>
    </q-card>
  </q-page>
</template>

<script setup>
import { ref, onMounted, onBeforeUnmount } from 'vue'
import { get, post } from '@/utils/api'
import DemoPagoBcp from '@/components/DemoPagoBcp.vue'
const escrituraHabilitada = ref(false)
const periodo = ref(null)
const periodos = ref([])
let cargaActual = 0
const total = ref(0)
const filas = ref([])
const cargando = ref(false)
const guardando = ref(false)
const seleccionado = ref(null)
const orden = ref(null)
const error = ref('')
const simulado = ref(false)
const archivoQR = ref(null)
const qrUrl = ref('')
const columnas = [
  { name: 'nombre', label: 'Cliente', field: 'nombre_cliente', align: 'left' },
  { name: 'imei', label: 'IMEI', field: 'imei', align: 'left' },
  { name: 'monto', label: 'Anualidad Bs', field: 'monto_anual_bs', format: dinero, align: 'right' },
  { name: 'fin', label: 'Fin contrato', field: 'fecha_fin_contrato', align: 'left' },
  { name: 'estado', label: 'Renovación', field: 'estado_renovacion_original', align: 'left' },
]
function dinero(v) {
  return Number(v || 0).toLocaleString('es-BO', {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  })
}
function limpiarQR() {
  if (qrUrl.value) URL.revokeObjectURL(qrUrl.value)
  qrUrl.value = ''
}
function leerQR(file) {
  limpiarQR()
  if (file?.type?.startsWith('image/')) qrUrl.value = URL.createObjectURL(file)
}
function seleccionar(_evt, fila) {
  seleccionado.value = fila
  orden.value = null
  simulado.value = false
  archivoQR.value = null
  limpiarQR()
}
async function cargar() {
  if (periodo.value == null) return
  const carga = ++cargaActual
  cargando.value = true
  error.value = ''
  seleccionado.value = null
  orden.value = null
  simulado.value = false
  filas.value = []
  total.value = 0
  archivoQR.value = null
  limpiarQR()
  try {
    const r = await get('/candidatos', { periodo: periodo.value }, 'pagos')
    if (carga !== cargaActual) return
    filas.value = r.rows || []
    total.value = r.total || 0
  } catch (e) {
    if (carga === cargaActual) error.value = e.message
  } finally {
    if (carga === cargaActual) cargando.value = false
  }
}
async function crearBorrador() {
  if (!seleccionado.value || !escrituraHabilitada.value || guardando.value) return
  guardando.value = true
  error.value = ''
  try {
    const r = await post(
      '/borradores',
      { registro_id: seleccionado.value.registro_id, periodo: seleccionado.value.periodo },
      'pagos',
    )
    orden.value = r.orden
    await cargarOrdenSinDeseleccionar()
  } catch (e) {
    error.value = e.message
  } finally {
    guardando.value = false
  }
}
async function cargarOrdenSinDeseleccionar() {
  // Actualiza la lista para excluir solicitudes ya iniciadas; conserva la selección de la pantalla.
  const r = await get('/candidatos', { periodo: periodo.value }, 'pagos')
  filas.value = r.rows || []
  total.value = r.total || 0
}
onMounted(async () => {
  try {
    const estado = await get('/estado', {}, 'pagos')
    escrituraHabilitada.value = estado.escritura_habilitada === true
    periodos.value = Array.isArray(estado.periodos_habilitados)
      ? estado.periodos_habilitados.filter((p) => Number.isInteger(p) && p >= 2025 && p <= 2028)
      : []
    periodo.value = periodos.value.includes(2026) ? 2026 : (periodos.value[0] ?? null)
    if (periodo.value != null) await cargar()
    else error.value = 'No hay periodos BCP configurados. Solicita al administrador aplicar la migración 008.'
  } catch (e) {
    error.value = e.message
  }
})
onBeforeUnmount(limpiarQR)
</script>
