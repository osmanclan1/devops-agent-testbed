# React + Vite

This template provides a minimal setup to get React working in Vite with HMR and some Oxlint rules.

Currently, two official plugins are available:

- [@vitejs/plugin-react](https://github.com/vitejs/vite-plugin-react/blob/main/packages/plugin-react) uses [Oxc](https://oxc.rs)
- [@vitejs/plugin-react-swc](https://github.com/vitejs/vite-plugin-react/blob/main/packages/plugin-react-swc) uses [SWC](https://swc.rs/)

## React Compiler

The React Compiler is not enabled on this template because of its impact on dev & build performances. To add it, see [this documentation](https://react.dev/learn/react-compiler/installation).

## Expanding the Oxlint configuration

If you are developing a production application, we recommend using TypeScript with type-aware lint rules enabled. Check out the [TS template](https://github.com/vitejs/vite/tree/main/packages/create-vite/template-react-ts) for information on how to integrate TypeScript and Oxlint's TypeScript related rules in your project.

## Container image

The app is built and served by a two-stage image ([`Dockerfile`](Dockerfile)): `node:22-alpine`
builds `dist/`, and `nginx:alpine` serves it. Only `dist/` crosses the stage boundary — the
runtime image contains no Node.js, no `node_modules` and no source.

```bash
docker build -t devops-agent-testbed:local .
docker run --rm -p 8080:80 devops-agent-testbed:local
# http://localhost:8080
```

Served routes:

| Path | Behaviour |
| --- | --- |
| `/` | the SPA document |
| any unknown path (e.g. `/unit/1/lesson/1a`) | SPA fallback → `index.html` (200), so client-side deep links work |
| `/assets/*` | content-hashed bundles, `Cache-Control: public, immutable`; a miss is a real 404 |
| `/healthz` | `200 ok`, no access log — probe/smoke-test target |

Run the smoke test against any built image:

```bash
bash ci/smoke-test.sh devops-agent-testbed:local
```

## CI/CD

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) runs one job on every pull request and
on pushes to `main`, with each step gating the next:

1. checkout + Node.js setup (both actions pinned to commit SHAs)
2. `npm ci`
3. `npm run lint`
4. `npm run build`, then verify `dist/index.html` is non-empty and hashed assets emitted
5. upload `dist/` as a build artifact (7-day retention)
6. `docker build`
7. smoke-test the built image (root, a deep link, the hashed bundle, a missing-asset 404)
8. **security gate**: Trivy (pinned `v0.74.0`) fails the build on `CRITICAL` findings that have
   a fix available (`--ignore-unfixed`) — this runs *before* any push
9. push `ghcr.io/osmanclan1/devops-agent-testbed:<git-sha>` and `:latest` — **`main` only**,
   authenticated with the workflow's own `GITHUB_TOKEN` (`packages: write`), so no
   hand-managed registry secret is required

Pull requests run steps 1–8 and stop short of the push.
