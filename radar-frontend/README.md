# Panel GPS Radar (radar-frontend)

## Install the dependencies

```bash
pnpm install
# or: yarn/npm/bun install
```

### Start the app in development mode (HMR, error reporting, etc.)

```bash
quasar dev
```

For the mobile PWA, configure `QCLI_API_URL` in a local `.env` file using
`.env.example` as a template. In production it must point to the HTTPS backend
URL, and the backend's `CORS_ORIGIN` must allow the deployed frontend origin.
The camera requires HTTPS (or localhost).

### Format & Lint the files

```bash
pnpm run lint
# or: yarn/npm/bun run lint
```

...or just check formatting & linting:

```bash
pnpm run lint:check
# or: yarn/npm/bun run lint:check
```

### Build the app for production

```bash
quasar build
```

Build the installable PWA with `npm run build:pwa` (or start it locally with
`npm run dev:pwa`).

### Customize the configuration

See [Configuring quasar.config.js](https://v2.quasar.dev/quasar-cli-vite/quasar-config-file).
