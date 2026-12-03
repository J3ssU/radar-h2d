<template>
  <q-layout view="lHh Lpr lFf">
    <q-page-container class="bg-grey-2">
      <q-page class="flex flex-center q-pa-md">
        <q-card flat bordered style="width: 380px; max-width: 100%">
          <q-form @submit="entrar">
            <q-card-section class="q-gutter-y-md">
              <div class="text-h5">Sistema Radar H2D</div>
              <div class="text-grey-7">Inicia sesión para continuar</div>
              <q-banner v-if="error" rounded class="bg-red-1 text-negative" role="alert">{{
                error
              }}</q-banner>
              <q-input
                v-model="email"
                outlined
                type="email"
                label="Correo"
                autocomplete="username"
                :disable="cargando"
                :rules="[(v) => !!v.trim() || 'Escribe tu correo']"
              />
              <q-input
                v-model="password"
                outlined
                label="Contraseña"
                autocomplete="current-password"
                :type="verClave ? 'text' : 'password'"
                :disable="cargando"
                :rules="[(v) => !!v || 'Escribe tu contraseña']"
              >
                <template #append>
                  <q-icon
                    :name="verClave ? 'visibility_off' : 'visibility'"
                    class="cursor-pointer"
                    @click="verClave = !verClave"
                  />
                </template>
              </q-input>
            </q-card-section>
            <q-card-actions class="q-px-md q-pb-md">
              <q-btn
                type="submit"
                color="primary"
                class="full-width"
                no-caps
                label="Entrar"
                :loading="cargando"
              />
            </q-card-actions>
          </q-form>
        </q-card>
      </q-page>
    </q-page-container>
  </q-layout>
</template>

<script setup>
import { ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { iniciarSesion } from '@/utils/sesion'

const router = useRouter()
const route = useRoute()
const email = ref('')
const password = ref('')
const verClave = ref(false)
const cargando = ref(false)
const error = ref('')

async function entrar() {
  if (cargando.value) return
  cargando.value = true
  error.value = ''
  try {
    await iniciarSesion(email.value, password.value)
    const destino = typeof route.query.volver === 'string' ? route.query.volver : '/'
    router.replace(destino.startsWith('/') && !destino.startsWith('//') ? destino : '/')
  } catch (e) {
    error.value = e.message
    password.value = ''
  } finally {
    cargando.value = false
  }
}
</script>
