const routes = [
  { path: '/login', component: () => import('@/pages/LoginPage.vue') },
  {
    path: '/',
    component: () => import('@/layouts/MainLayout.vue'),
    meta: { requiereSesion: true },
    children: [
      { path: '', component: () => import('@/pages/DashboardPage.vue') },
      { path: 'cobranza', component: () => import('@/pages/CobranzaPage.vue') },
      {
        path: 'pagos-anuales',
        component: () => import('@/pages/PagosAnualesPage.vue'),
        meta: { soloCobranza: true },
      },
      { path: 'inventario', component: () => import('@/pages/InventarioPage.vue') },
      {
        path: 'usuarios',
        component: () => import('@/pages/UsuariosPage.vue'),
        meta: { soloAdmin: true },
      },
    ],
  },

  // Always leave this as last one,
  // but you can also remove it
  {
    path: '/:catchAll(.*)*',
    component: () => import('@/pages/ErrorNotFound.vue'),
  },
]

export default routes
