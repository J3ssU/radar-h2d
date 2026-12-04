<template>
  <q-page padding class="q-gutter-y-md">
    <div class="row items-center justify-between q-gutter-y-sm">
      <div>
        <div class="text-h5">Inventario de equipos</div>
        <div class="text-caption text-grey-7">Escanea un IMEI o escríbelo para buscar o registrar un equipo.</div>
      </div>
      <q-btn flat no-caps icon="refresh" label="Limpiar" @click="limpiarBusqueda" />
    </div>

    <q-banner rounded class="bg-blue-1 text-blue-10">
      Si el IMEI ya existe, verás los equipos asociados. Puedes continuar con otra alta, pero te pediremos
      confirmar el duplicado.
    </q-banner>

    <q-card flat bordered>
      <q-card-section class="row q-col-gutter-sm items-start">
        <div class="col-12 col-md">
          <q-input
            v-model="imeiBusqueda"
            outlined
            clearable
            type="tel"
            inputmode="numeric"
            label="IMEI (15 dígitos)"
            autocomplete="off"
            @keyup.enter="buscar"
          >
            <template #prepend><q-icon name="search" /></template>
          </q-input>
        </div>
        <div class="col-6 col-md-auto">
          <q-btn outline color="primary" no-caps icon="photo_camera" label="Escanear" @click="abrirCamara" />
        </div>
        <div class="col-6 col-md-auto">
          <q-btn color="primary" no-caps icon="search" label="Buscar" :loading="buscando" @click="buscar" />
        </div>
      </q-card-section>
    </q-card>

    <q-banner v-if="error" rounded class="bg-negative text-white" role="alert">{{ error }}</q-banner>
    <q-banner v-if="exito" rounded class="bg-green-1 text-positive" role="status">{{ exito }}</q-banner>

    <section v-if="busquedaHecha">
      <div class="row items-center justify-between q-mb-sm">
        <div class="text-subtitle1">
          {{ equipos.length ? `Coincidencias (${equipos.length})` : 'No se encontró ese IMEI' }}
        </div>
        <q-btn
          color="primary"
          no-caps
          icon="add"
          label="Registrar equipo"
          :disable="!imeiValido"
          @click="abrirNuevo"
        />
      </div>
      <q-banner v-if="equipos.length > 1" rounded class="bg-orange-1 text-orange-10 q-mb-sm">
        Este IMEI ya aparece en {{ equipos.length }} equipos. Revísalos antes de crear otro.
      </q-banner>
      <div class="row q-col-gutter-md">
        <div v-for="equipo in equipos" :key="equipo.id" class="col-12 col-lg-6">
          <q-card flat bordered>
            <q-card-section class="row items-start no-wrap q-gutter-sm">
              <div class="col">
                <div class="text-subtitle1">{{ equipo.nombre_cliente || 'Sin cliente asignado' }}</div>
                <div class="text-body2">IMEI: <b>{{ equipo.imei }}</b></div>
                <div class="text-body2">Placa: {{ equipo.placa || '—' }} · {{ equipo.organizacion }}</div>
                <div class="text-caption text-grey-7">
                  Documento: {{ equipo.documento_cliente || '—' }} · Estado: {{ equipo.estado_contrato || '—' }}
                </div>
              </div>
              <q-btn flat dense no-caps icon="edit" label="Ver / editar" @click="editar(equipo.id)" />
            </q-card-section>
          </q-card>
        </div>
      </div>
    </section>

    <q-dialog v-model="camaraAbierta" @hide="detenerCamara">
      <q-card style="width: min(94vw, 560px)">
        <q-card-section class="row items-center">
          <div class="text-h6">Escanear IMEI</div>
          <q-space />
          <q-btn v-close-popup flat round dense icon="close" aria-label="Cerrar cámara" />
        </q-card-section>
        <q-card-section>
          <video ref="video" class="video-escaner" autoplay muted playsinline />
          <div v-if="errorCamara" class="text-negative q-mt-sm" role="alert">{{ errorCamara }}</div>
          <div class="text-caption text-grey-7 q-mt-sm">Centra el código de barras dentro del recuadro.</div>
        </q-card-section>
        <q-card-actions align="right">
          <q-btn flat no-caps label="Escribir IMEI" @click="camaraAbierta = false" />
        </q-card-actions>
      </q-card>
    </q-dialog>

    <q-dialog v-model="formularioAbierto" persistent>
      <q-card class="formulario-equipo">
        <q-card-section class="row items-center">
          <div class="text-h6">{{ equipoId ? 'Editar equipo' : 'Registrar equipo' }}</div>
          <q-space />
          <q-btn flat round dense icon="close" aria-label="Cerrar formulario" @click="cerrarFormulario" />
        </q-card-section>

        <q-card-section class="formulario-contenido">
            <q-banner v-if="errorFormulario" rounded class="bg-negative text-white q-mb-md" role="alert">
              {{ errorFormulario }}
            </q-banner>
            <q-banner v-if="duplicadosConfirmacion.length" rounded class="bg-orange-1 text-orange-10 q-mb-md">
            <div class="text-weight-medium">El IMEI coincide con estos equipos:</div>
            <ul class="q-my-sm">
              <li v-for="d in duplicadosConfirmacion" :key="d.id">
                #{{ d.id }} · {{ d.nombre_cliente || 'Sin cliente' }} · {{ d.placa || 'Sin placa' }} · {{ d.organizacion }}
              </li>
            </ul>
            <q-btn
              color="orange-10"
              no-caps
              label="Guardar de todas formas"
              :loading="guardando"
              @click="guardar(true)"
            />
          </q-banner>

          <q-form class="q-gutter-y-md" @submit.prevent="guardar(false)">
            <div class="row q-col-gutter-sm">
              <div class="col-12 col-sm-6">
                <q-select
                  v-model="form.organizacion_id"
                  outlined
                  emit-value
                  map-options
                  label="Organización"
                  :options="opcionesOrganizacion"
                  :disable="!!equipoId"
                  :rules="[(v) => !!v || 'Selecciona una organización']"
                />
              </div>
              <div class="col-12 col-sm-6">
                <q-input
                  v-model="form.imei"
                  outlined
                  label="IMEI"
                  inputmode="numeric"
                  maxlength="17"
                  :rules="[reglaImei]"
                  @update:model-value="duplicadosConfirmacion = []"
                />
              </div>
            </div>

            <div class="text-subtitle2">Cliente</div>
            <q-input
              v-model="buscarCliente"
              outlined
              dense
              clearable
              label="Buscar cliente existente por nombre o documento"
              debounce="300"
              @update:model-value="cargarClientes"
            >
              <template #prepend><q-icon name="person_search" /></template>
            </q-input>
            <q-list v-if="clientes.length" bordered separator class="sugerencias-clientes">
              <q-item v-for="cliente in clientes" :key="cliente.documento || cliente.nombre" clickable @click="seleccionarCliente(cliente)">
                <q-item-section>
                  <q-item-label>{{ cliente.nombre }}</q-item-label>
                  <q-item-label caption>{{ cliente.documento || 'Sin documento' }} · {{ cliente.equipos }} equipos</q-item-label>
                </q-item-section>
                <q-item-section side><q-icon name="chevron_right" /></q-item-section>
              </q-item>
            </q-list>
            <div class="row q-col-gutter-sm">
              <div class="col-12 col-md-6"><q-input v-model="form.nombre_cliente" outlined label="Nombre del cliente" /></div>
              <div class="col-12 col-md-6"><q-input v-model="form.documento_cliente" outlined label="Documento" /></div>
              <div class="col-12 col-md-6"><q-input v-model="form.telefono_1" outlined label="Teléfono principal" /></div>
              <div class="col-12 col-md-6"><q-input v-model="form.telefono_2" outlined label="Teléfono alternativo" /></div>
            </div>

            <div class="text-subtitle2">Equipo y vehículo</div>
            <div class="row q-col-gutter-sm">
              <div class="col-12 col-sm-6"><q-input v-model="form.sim" outlined label="SIM" /></div>
              <div class="col-12 col-sm-6"><q-input v-model="form.operador" outlined label="Operador" /></div>
              <div class="col-12 col-sm-6"><q-input v-model="form.modelo_gps" outlined label="Modelo GPS" /></div>
              <div class="col-12 col-sm-6"><q-input v-model="form.estado_gps" outlined label="Estado del equipo" /></div>
              <div class="col-12 col-sm-6"><q-input v-model="form.tipo_vehiculo" outlined label="Tipo de vehículo" /></div>
              <div class="col-12 col-sm-6"><q-input v-model="form.modelo_vehiculo" outlined label="Modelo de vehículo" /></div>
              <div class="col-12 col-sm-4"><q-input v-model="form.placa" outlined label="Placa" /></div>
              <div class="col-12 col-sm-4"><q-input v-model="form.chasis" outlined label="Chasis" /></div>
              <div class="col-12 col-sm-4"><q-input v-model="form.motor" outlined label="Motor" /></div>
              <div class="col-12 col-sm-6"><q-input v-model="form.sucursal" outlined label="Sucursal" /></div>
              <div class="col-12 col-sm-6"><q-input v-model="form.comercial" outlined label="Comercial" /></div>
            </div>

            <div v-if="!equipoId" class="text-subtitle2">Contrato (opcional)</div>
            <div v-if="!equipoId" class="row q-col-gutter-sm">
              <div class="col-12 col-sm-6"><q-input v-model="form.fecha_inicio_contrato" outlined type="date" label="Inicio" stack-label /></div>
              <div class="col-12 col-sm-6"><q-input v-model="form.fecha_fin_contrato" outlined type="date" label="Vencimiento" stack-label /></div>
              <div class="col-12 col-sm-6"><q-input v-model="form.importe_contrato" outlined type="number" min="0" step="0.01" label="Importe (Bs)" /></div>
            </div>
            <q-banner v-else rounded class="bg-grey-2 text-grey-9">
              <div class="text-subtitle2">Contrato actual</div>
              <div>Inicio: {{ form.fecha_inicio_contrato || 'Sin fecha' }} · Vencimiento: {{ form.fecha_fin_contrato || 'Sin fecha' }}</div>
              <div>Importe: {{ form.importe_contrato === '' ? 'Sin importe' : `${form.importe_contrato} Bs` }} · Estado: {{ form.estado_contrato || '—' }}</div>
              Para cambiar fechas o registrar una renovación, usa la acción «Renovar» en el panel de cobranza.
            </q-banner>
            <q-input v-model="form.notas" outlined type="textarea" autogrow label="Notas" />
            <div class="text-caption text-grey-7">
              El estado de vencimiento se calcula desde la fecha del contrato. Este formulario no registra pagos ni renovaciones.
            </div>
            <div class="row justify-end q-gutter-sm">
              <q-btn flat no-caps label="Cancelar" @click="cerrarFormulario" />
              <q-btn type="submit" color="primary" no-caps :label="equipoId ? 'Guardar cambios' : 'Guardar equipo'" :loading="guardando" />
            </div>
          </q-form>
        </q-card-section>
      </q-card>
    </q-dialog>
  </q-page>
</template>

<script setup>
import { BrowserMultiFormatReader } from '@zxing/browser'
import { computed, nextTick, onMounted, onUnmounted, reactive, ref } from 'vue'
import { get, post, put } from '@/utils/api'
import { extraerImei, limpiarImei, imeiValido as esImeiValido, mensajeImei } from '@/utils/imei'

const lector = new BrowserMultiFormatReader()
const video = ref(null)
const controlesCamara = ref(null)
const camaraAbierta = ref(false)
const errorCamara = ref('')
const imeiBusqueda = ref('')
const equipos = ref([])
const organizaciones = ref([])
const clientes = ref([])
const buscarCliente = ref('')
const formularioAbierto = ref(false)
const equipoId = ref(null)
const duplicadosConfirmacion = ref([])
const errorFormulario = ref('')
const buscando = ref(false)
const guardando = ref(false)
const busquedaHecha = ref(false)
const error = ref('')
const exito = ref('')

const FORM_VACIO = () => ({
  organizacion_id: null,
  imei: '', sim: '', operador: '', nombre_cliente: '', documento_cliente: '', telefono_1: '', telefono_2: '',
  modelo_gps: '', tipo_vehiculo: '', modelo_vehiculo: '', placa: '', chasis: '', motor: '',
  sucursal: '', comercial: '', estado_gps: '', fecha_entrega: '', fecha_activacion: '',
  fecha_inicio_contrato: '', fecha_fin_contrato: '', importe_contrato: '', notas: '',
})
const form = reactive(FORM_VACIO())
const opcionesOrganizacion = computed(() => organizaciones.value.map((o) => ({ label: o.nombre, value: o.id })))
const imeiValido = computed(() => esImeiValido(imeiBusqueda.value))
const versionEquipo = ref(null)
const imeiOriginal = ref('')
// Un IMEI antiguo ya guardado (aunque sea raro) no bloquea editar otros datos; uno nuevo o cambiado sí se valida.
const reglaImei = (v) => (equipoId.value && limpiarImei(v) === imeiOriginal.value) || mensajeImei(v)

async function buscar() {
  error.value = ''
  exito.value = ''
  if (!imeiValido.value) {
    error.value = mensajeImei(imeiBusqueda.value) === true ? '' : `${mensajeImei(imeiBusqueda.value)}.`
    return
  }
  buscando.value = true
  try {
    const resultado = await get('/equipos', { imei: imeiBusqueda.value.replace(/[ -]/g, '') }, 'inventario')
    equipos.value = resultado.equipos
    busquedaHecha.value = true
  } catch (e) {
    error.value = e.message
  } finally {
    buscando.value = false
  }
}

function abrirNuevo() {
  equipoId.value = null
  versionEquipo.value = null
  Object.assign(form, FORM_VACIO(), { imei: imeiBusqueda.value.replace(/[ -]/g, '') })
  buscarCliente.value = ''
  clientes.value = []
  duplicadosConfirmacion.value = []
  errorFormulario.value = ''
  formularioAbierto.value = true
}

async function editar(id) {
  error.value = ''
  try {
    const { equipo } = await get(`/equipos/${id}`, {}, 'inventario')
    equipoId.value = equipo.id
    versionEquipo.value = equipo.version
    imeiOriginal.value = limpiarImei(equipo.imei)
    Object.assign(form, FORM_VACIO(), equipo, { importe_contrato: equipo.importe_contrato ?? '' })
    buscarCliente.value = equipo.nombre_cliente || ''
    clientes.value = []
    duplicadosConfirmacion.value = []
    errorFormulario.value = ''
    formularioAbierto.value = true
  } catch (e) {
    error.value = `No se pudo abrir el equipo. ${e.message}`
  }
}

async function cargarClientes(texto) {
  const q = String(texto || '').trim()
  if (q.length < 2) {
    clientes.value = []
    return
  }
  try {
    clientes.value = (await get('/clientes', { q }, 'inventario')).clientes
  } catch {
    clientes.value = []
  }
}

function seleccionarCliente(cliente) {
  form.nombre_cliente = cliente.nombre || ''
  form.documento_cliente = cliente.documento || ''
  form.telefono_1 = cliente.telefono_1 || ''
  form.telefono_2 = cliente.telefono_2 || ''
  buscarCliente.value = cliente.nombre || ''
  clientes.value = []
}

async function guardar(confirmarDuplicado) {
  if (guardando.value) return
  guardando.value = true
  error.value = ''
  errorFormulario.value = ''
  duplicadosConfirmacion.value = []
  try {
    const datos = { ...form, confirmar_duplicado: confirmarDuplicado }
    if (equipoId.value) datos.version = versionEquipo.value
    const resultado = equipoId.value
      ? await put(`/equipos/${equipoId.value}`, datos, 'inventario')
      : await post('/equipos', datos, 'inventario')
    const mensaje = equipoId.value ? 'Cambios guardados.' : `Equipo #${resultado.id} registrado.`
    if (resultado.sin_cambios) exito.value = 'No había cambios que guardar.'
    else exito.value = resultado.duplicados?.length
      ? `${mensaje} Se guardó con IMEI repetido, como confirmaste.`
      : mensaje
    formularioAbierto.value = false
    if (imeiValido.value) await buscar()
  } catch (e) {
    if (e.status === 409 && e.detalles?.conflicto_version) {
      // Otra persona editó el equipo: recargamos lo actual para que revise y reaplique sus cambios.
      const id = equipoId.value
      formularioAbierto.value = false
      await editar(id)
      errorFormulario.value = e.message
    } else if (e.status === 409 && Array.isArray(e.detalles?.duplicados)) {
      duplicadosConfirmacion.value = e.detalles.duplicados
    } else {
      errorFormulario.value = e.message
    }
  } finally {
    guardando.value = false
  }
}

function cerrarFormulario() {
  formularioAbierto.value = false
  errorFormulario.value = ''
  duplicadosConfirmacion.value = []
}

async function abrirCamara() {
  error.value = ''
  errorCamara.value = ''
  if (!window.isSecureContext || !navigator.mediaDevices?.getUserMedia) {
    error.value = 'La cámara requiere HTTPS. También funciona en localhost; puedes escribir el IMEI mientras tanto.'
    return
  }
  camaraAbierta.value = true
  await nextTick()
  try {
    controlesCamara.value = await lector.decodeFromVideoDevice(undefined, video.value, (resultado) => {
      if (!resultado) return
      // Lecturas con dígitos de más/menos o dígito de control malo se ignoran y la cámara sigue buscando.
      const imei = extraerImei(resultado.getText())
      if (!imei) return
      imeiBusqueda.value = imei
      detenerCamara()
      camaraAbierta.value = false
      buscar()
    })
  } catch {
    errorCamara.value = 'No se pudo iniciar la cámara. Revisa el permiso del navegador o escribe el IMEI.'
  }
}

function detenerCamara() {
  controlesCamara.value?.stop()
  controlesCamara.value = null
}

function limpiarBusqueda() {
  imeiBusqueda.value = ''
  equipos.value = []
  busquedaHecha.value = false
  error.value = ''
  exito.value = ''
}

onMounted(async () => {
  try {
    organizaciones.value = (await get('/organizaciones', {}, 'inventario')).organizaciones
  } catch (e) {
    error.value = `No se pudieron cargar las organizaciones. ${e.message}`
  }
})
onUnmounted(detenerCamara)
</script>

<style scoped>
.video-escaner {
  display: block;
  width: 100%;
  min-height: 240px;
  max-height: 60vh;
  object-fit: cover;
  background: #111;
  border-radius: 8px;
}

.formulario-equipo {
  width: min(96vw, 960px);
  max-width: 960px;
}

.formulario-contenido {
  max-height: min(76vh, 820px);
  overflow-y: auto;
}

.sugerencias-clientes {
  max-height: 240px;
  overflow-y: auto;
}
</style>
