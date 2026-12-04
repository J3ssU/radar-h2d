<template>
  <q-layout view="lHh Lpr lFf">
    <q-header elevated class="bg-primary text-white">
      <q-toolbar>
        <q-toolbar-title>Sistema Radar H2D</q-toolbar-title>
        <q-tabs shrink no-caps>
          <q-route-tab to="/" exact label="Panel" />
          <q-route-tab to="/inventario" label="Inventario" />
          <q-route-tab to="/cobranza" label="Cobranza" />
          <q-route-tab v-if="puedeRenovar" to="/pagos-anuales" label="Anualidades BCP" />
          <q-route-tab v-if="esAdmin" to="/usuarios" label="Usuarios" />
        </q-tabs>
        <q-btn flat no-caps icon="account_circle" :label="sesion?.email" class="gt-sm q-ml-sm">
          <q-menu>
            <q-list style="min-width: 200px">
              <q-item-label header>{{ etiquetaRol }}</q-item-label>
              <q-item v-close-popup clickable @click="salir">
                <q-item-section avatar><q-icon name="logout" /></q-item-section>
                <q-item-section>Cerrar sesión</q-item-section>
              </q-item>
            </q-list>
          </q-menu>
        </q-btn>
        <q-btn flat round icon="logout" class="lt-md" aria-label="Cerrar sesión" @click="salir" />
      </q-toolbar>
    </q-header>

    <q-page-container class="bg-grey-2">
      <router-view />
    </q-page-container>
  </q-layout>
</template>

<script setup>
import { computed } from 'vue'
import { useRouter } from 'vue-router'
import { cerrarSesion, esAdmin, rol, sesion, puedeRenovar } from '@/utils/sesion'

const router = useRouter()
const ROLES = { admin: 'Administrador', cobrador: 'Cobrador', lector: 'Lector' }
const etiquetaRol = computed(() => ROLES[rol.value] || '')

function salir() {
  cerrarSesion()
  router.replace('/login')
}
</script>
