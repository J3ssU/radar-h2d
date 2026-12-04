import { defineRouter } from '#q-app'
import {
  createMemoryHistory,
  createRouter,
  createWebHashHistory,
  createWebHistory,
} from 'vue-router'

import routes from './routes.js'
import { esAdmin, haySesionActiva, verificarSesion, puedeRenovar } from '@/utils/sesion'

/*
 * If not building with SSR mode, you can
 * directly export the Router instantiation;
 *
 * The function below can be async too; either use
 * async/await or return a Promise which resolves
 * with the Router instance.
 */

export default defineRouter((/* { store, ssrContext } */) => {
  const createHistory = import.meta.env.QUASAR_SERVER
    ? createMemoryHistory
    : import.meta.env.QUASAR_VUE_ROUTER_MODE === 'history'
      ? createWebHistory
      : createWebHashHistory

  const Router = createRouter({
    scrollBehavior: () => ({ left: 0, top: 0 }),
    routes,

    // Leave this as is and make changes in quasar.conf.js instead!
    // quasar.conf.js -> build -> vueRouterMode
    // quasar.conf.js -> build -> publicPath
    history: createHistory(import.meta.env.QUASAR_VUE_ROUTER_BASE),
  })

  // La sesión guardada se comprueba una vez al abrir la app (rol vigente, cuenta no desactivada).
  let verificada = false
  Router.beforeEach(async (to) => {
    if (!verificada && haySesionActiva.value) {
      verificada = true
      await verificarSesion()
    }
    if (to.matched.some((r) => r.meta.requiereSesion) && !haySesionActiva.value)
      return { path: '/login', query: to.fullPath === '/' ? {} : { volver: to.fullPath } }
    if (to.path === '/login' && haySesionActiva.value) return { path: '/' }
    if (to.matched.some((r) => r.meta.soloCobranza) && !puedeRenovar.value) return { path: '/' }
    if (to.matched.some((r) => r.meta.soloAdmin) && !esAdmin.value) return { path: '/' }
  })

  return Router
})
