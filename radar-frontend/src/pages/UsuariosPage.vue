<template>
  <q-page padding class="q-gutter-y-md">
    <div class="row items-center justify-between">
      <div>
        <div class="text-h5">Usuarios y roles</div>
        <div class="text-caption text-grey-7">
          Administrador: todo, incluido gestionar usuarios. Cobrador: consulta y renueva contratos.
          Lector: solo consulta.
        </div>
      </div>
      <q-btn flat no-caps icon="refresh" label="Actualizar" :loading="cargando" @click="cargar" />
    </div>

    <q-banner v-if="error" rounded class="bg-negative text-white">{{ error }}</q-banner>
    <q-banner v-if="exito" rounded class="bg-green-1 text-positive" role="status">{{
      exito
    }}</q-banner>

    <q-card flat bordered>
      <q-card-section>
        <div class="text-subtitle1 q-mb-sm">Dar o cambiar acceso</div>
        <q-form class="row q-col-gutter-sm items-start" @submit="asignar">
          <div class="col-12 col-md-5">
            <q-input
              v-model="nuevo.email"
              dense
              outlined
              type="email"
              label="Correo de la cuenta"
              :rules="[(v) => !!v.trim() || 'Escribe el correo']"
            />
          </div>
          <div class="col-6 col-md-3">
            <q-select
              v-model="nuevo.rol"
              dense
              outlined
              emit-value
              map-options
              label="Rol"
              :options="ROLES"
            />
          </div>
          <div class="col-6 col-md-2">
            <q-toggle v-model="nuevo.activo" label="Activo" />
          </div>
          <div class="col-12 col-md-2">
            <q-btn type="submit" color="primary" no-caps label="Guardar" :loading="guardando" />
          </div>
        </q-form>
        <div class="text-caption text-grey-7">
          La cuenta debe existir antes: créala y confirma su correo en Supabase → Authentication →
          Users.
        </div>
      </q-card-section>
    </q-card>

    <q-card flat bordered>
      <q-table
        flat
        :rows="filas"
        :columns="columnas"
        row-key="user_id"
        :loading="cargando"
        hide-pagination
        :rows-per-page-options="[0]"
        no-data-label="No hay usuarios"
      >
        <template #body-cell-rol="props">
          <q-td :props="props">
            <q-badge :color="COLOR[props.row.rol] || 'grey'" :label="etiqueta(props.row.rol)" />
          </q-td>
        </template>
        <template #body-cell-activo="props">
          <q-td :props="props">
            <q-badge
              :color="props.row.activo ? 'positive' : 'grey'"
              :label="props.row.activo ? 'Activo' : 'Desactivado'"
            />
          </q-td>
        </template>
        <template #body-cell-acciones="props">
          <q-td :props="props">
            <q-btn flat dense no-caps color="primary" label="Editar" @click="editar(props.row)" />
          </q-td>
        </template>
      </q-table>
    </q-card>
  </q-page>
</template>

<script setup>
import { onMounted, reactive, ref } from 'vue'
import { get, post } from '@/utils/api'
import { momento } from '@/utils/formato'

const ROLES = [
  { label: 'Administrador', value: 'admin' },
  { label: 'Cobrador', value: 'cobrador' },
  { label: 'Lector', value: 'lector' },
]
const COLOR = { admin: 'deep-purple', cobrador: 'primary', lector: 'teal' }
const etiqueta = (r) => ROLES.find((x) => x.value === r)?.label ?? r

const filas = ref([])
const cargando = ref(false)
const guardando = ref(false)
const error = ref('')
const exito = ref('')
const nuevo = reactive({ email: '', rol: 'lector', activo: true })

const columnas = [
  { name: 'email', label: 'Correo', field: 'email', align: 'left', sortable: true },
  { name: 'rol', label: 'Rol', field: 'rol', align: 'left' },
  { name: 'activo', label: 'Estado', field: 'activo', align: 'left' },
  {
    name: 'cambio',
    label: 'Último cambio',
    field: 'actualizado_en',
    align: 'left',
    format: (v) => momento(v),
  },
  { name: 'acciones', label: '', field: 'user_id', align: 'right' },
]

async function cargar() {
  cargando.value = true
  error.value = ''
  try {
    filas.value = (await get('/', {}, 'usuarios')).usuarios
  } catch (e) {
    error.value = `No se pudieron cargar los usuarios. ${e.message}`
  } finally {
    cargando.value = false
  }
}

function editar(u) {
  Object.assign(nuevo, { email: u.email, rol: u.rol, activo: u.activo })
  exito.value = ''
}

async function asignar() {
  if (guardando.value) return
  guardando.value = true
  error.value = ''
  exito.value = ''
  try {
    await post(
      '/acceso',
      { email: nuevo.email.trim(), rol: nuevo.rol, activo: nuevo.activo },
      'usuarios',
    )
    exito.value = `Acceso de ${nuevo.email.trim()} guardado.`
    await cargar()
  } catch (e) {
    error.value = e.message
  } finally {
    guardando.value = false
  }
}

onMounted(cargar)
</script>
