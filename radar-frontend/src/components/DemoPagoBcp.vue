<template>
  <q-card flat bordered>
    <q-card-section class="q-gutter-y-md">
      <div class="text-h6">Prueba de pago BCP — Bs 1</div>
      <q-banner rounded class="bg-blue-1 text-blue-10">
        <b>Demostración con verificación manual.</b> Genera el QR por Bs 1 en Banca Móvil BCP. El
        administrador debe comprobar el abono en su propia banca antes de registrar la confirmación.
        Este flujo solo actualiza el registro de demostración; no renueva contratos reales.
      </q-banner>
      <q-btn
        outline
        no-caps
        label="Actualizar estado de la prueba"
        :loading="cargando"
        :disable="confirmando"
        @click="cargar"
      />
      <q-banner v-if="error" role="alert" class="bg-negative text-white">{{ error }}</q-banner>
      <div v-if="demo" class="q-gutter-y-sm" aria-live="polite">
        <div><b>Código:</b> {{ demo.codigo }}</div>
        <div><b>Cliente:</b> {{ demo.nombre_cliente }}</div>
        <div><b>IMEI ficticio:</b> {{ demo.imei_demo }}</div>
        <div class="text-h5">{{ bs(demo.monto_bs) }} · {{ demo.moneda }}</div>
        <q-badge
          :color="demo.estado === 'RENOVADO_DEMO' ? 'positive' : 'warning'"
          :label="demo.estado === 'RENOVADO_DEMO' ? 'RENOVADO (DEMO)' : demo.estado"
        />
        <div v-if="demo.renovado_hasta">
          <b>Vencimiento de demostración:</b> {{ fecha(demo.renovado_hasta) }}
        </div>
        <div v-if="demo.codigo_transaccion_bcp">
          <b>Referencia BCP registrada manualmente:</b> {{ demo.codigo_transaccion_bcp }}
        </div>
        <div v-if="demo.confirmado_en">
          <b>Verificación manual registrada:</b> {{ momento(demo.confirmado_en) }}
        </div>
        <q-banner v-if="demo.estado === 'RENOVADO_DEMO'" class="bg-green-1 text-green-10">
          RENOVADO (DEMO). Confirmación manual registrada en Supabase; BCP no envió una confirmación
          automática.
        </q-banner>
      </div>
      <q-file
        v-model="archivo"
        outlined
        clearable
        accept="image/png,image/jpeg,image/webp"
        label="Cargar localmente QR BCP de Bs 1"
        @update:model-value="leerQR"
      />
      <q-img
        v-if="qrUrl"
        :src="qrUrl"
        alt="QR de Bs 1 seleccionado por el usuario para la demostración"
        fit="contain"
        style="max-width: 320px; height: 320px"
      />
      <div class="text-caption">
        La imagen permanece en este navegador y se elimina al salir. La aplicación no verifica el
        monto codificado en el QR: compruébalo en BCP antes de transferir.
      </div>
      <q-form
        v-if="esAdmin && demo?.estado === 'PENDIENTE'"
        class="q-gutter-y-md"
        @submit="confirmar"
      >
        <q-input
          v-model="referencia"
          outlined
          label="Referencia de transferencia comprobada en BCP"
          maxlength="100"
          :disable="confirmando"
          :rules="[
            (v) =>
              (v?.trim().length >= 4 && v.trim().length <= 100) ||
              'Escribe entre 4 y 100 caracteres',
          ]"
        />
        <q-checkbox
          v-model="comprobado"
          :disable="confirmando"
          label="Comprobé en mi propia banca BCP el abono real de Bs 1 y su referencia."
        />
        <div>
          <q-btn
            type="submit"
            no-caps
            color="primary"
            label="Registrar verificación manual de Bs 1 (demo)"
            :loading="confirmando"
            :disable="!puedeConfirmar"
          />
        </div>
      </q-form>
      <div v-if="!esAdmin" class="text-caption">
        Solo un administrador puede registrar la verificación manual.
      </div>
    </q-card-section>
  </q-card>
</template>

<script setup>
import { ref, computed, onMounted, onBeforeUnmount } from 'vue'
import { get, post } from '@/utils/api'
import { esAdmin } from '@/utils/sesion'
import { bs, fecha, momento } from '@/utils/formato'
const demo = ref(null)
const cargando = ref(false)
const confirmando = ref(false)
const error = ref('')
const referencia = ref('')
const comprobado = ref(false)
const archivo = ref(null)
const qrUrl = ref('')
const puedeConfirmar = computed(
  () =>
    esAdmin.value &&
    demo.value?.estado === 'PENDIENTE' &&
    !cargando.value &&
    !confirmando.value &&
    comprobado.value &&
    referencia.value.trim().length >= 4 &&
    referencia.value.trim().length <= 100,
)
function limpiarQR() {
  if (qrUrl.value) URL.revokeObjectURL(qrUrl.value)
  qrUrl.value = ''
}
function leerQR(file) {
  limpiarQR()
  if (file && ['image/png', 'image/jpeg', 'image/webp'].includes(file.type))
    qrUrl.value = URL.createObjectURL(file)
}
async function cargar() {
  cargando.value = true
  error.value = ''
  try {
    demo.value = (await get('/demo-bs1', {}, 'pagos')).demo
  } catch (e) {
    demo.value = null
    error.value = e.message
  } finally {
    cargando.value = false
  }
}
async function confirmar() {
  if (!puedeConfirmar.value) return
  confirmando.value = true
  error.value = ''
  try {
    const r = await post(
      '/demo-bs1/confirmar',
      { codigo_transaccion: referencia.value.trim(), comprobado_en_bcp: comprobado.value },
      'pagos',
    )
    // Solo muestra un estado confirmado después de recibirlo de Supabase.
    demo.value = r.demo
    referencia.value = ''
    comprobado.value = false
    await cargar()
  } catch (e) {
    // Ante respuesta perdida o conflicto, consulta el estado sin repetir la escritura.
    await cargar()
    error.value = e.message
    comprobado.value = false
  } finally {
    confirmando.value = false
  }
}
onMounted(cargar)
onBeforeUnmount(limpiarQR)
</script>
