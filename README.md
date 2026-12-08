# devops-agent-testbed

[![CI](https://github.com/osmanclan1/devops-agent-testbed/actions/workflows/ci.yml/badge.svg)](https://github.com/osmanclan1/devops-agent-testbed/actions/workflows/ci.yml)

A containerized React app with a gated CI/CD pipeline. Every change is linted, built, smoke-tested
as a running container, and scanned for vulnerabilities before an image can be published.

The React app itself is the stock Vite starter, kept deliberately small. **The pipeline is the
point of this repo**: it is a testbed for container build, test and release practices.

## Pipeline at a glance

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) runs one job on every pull request and on
pushes to `main`. Each step gates the next, so a failure stops the run before anything is published.

| # | Step | What it enforces |
| --- | --- | --- |
| 1 | Checkout + Node.js 22 | Actions pinned to commit SHAs, not tags |
| 2 | `npm ci` | Installs exactly what the lockfile says |
| 3 | `npm run lint` (oxlint) | Hard gate: 0 errors, 0 warnings |
| 4 | `npm run build` + artifact check | `dist/index.html` is non-empty and hashed assets were emitted |
| 5 | Upload `dist/` | Build artifact kept for 7 days |
| 6 | `docker build` | Two-stage image (see below) |
| 7 | Smoke test the image | Runs the container and asserts on real HTTP responses |
| 8 | **Trivy security gate** | Fails on `CRITICAL` findings that have a fix available |
| 9 | Push to GHCR | **`main` only**, tagged `:<git-sha>` and `:latest` |

Design choices worth noting:

- **Scan before publish.** The scan (step 8) runs before the push (step 9), so a vulnerable image
  is never published. A scan that runs after publishing is a report, not a gate.
- **The scanned image is the pushed image.** It is one job on purpose, so the exact image that
  passed the smoke test and the scan is the one that gets tagged and pushed.
- **No stored credentials.** Publishing uses the workflow's own `GITHUB_TOKEN`
  (`packages: write`), so there is no registry secret to create or rotate.
- **Least privilege.** The workflow requests `contents: read` and `packages: write`, nothing more.
- **Pull requests stop short of publishing.** They run steps 1-8 and never reach the push.

## Container image

A two-stage [`Dockerfile`](Dockerfile): `node:22-alpine` builds `dist/`, then `nginx:alpine` serves
it. Only `dist/` crosses the stage boundary, so the runtime image contains no Node.js, no
`node_modules` and no source.

```bash
docker build -t devops-agent-testbed:local .
docker run --rm -p 8080:80 devops-agent-testbed:local
# http://localhost:8080
```

Routes served by [`nginx.conf`](nginx.conf):

| Path | Behaviour |
| --- | --- |
| `/` | the SPA document |
| any unknown path (e.g. `/unit/1/lesson/1a`) | falls back to `index.html` (200), so client-side deep links work |
| `/assets/*` | content-hashed bundles with `Cache-Control: public, immutable`; a miss is a real 404 |
| `/healthz` | `200 ok`, no access log. Target for probes and the smoke test |

## Smoke test

[`ci/smoke-test.sh`](ci/smoke-test.sh) runs a built image, polls `/healthz` until it is reachable,
then checks that `/` and a deep link return the SPA document, the hashed bundle is served, and a
missing asset returns 404. Run it against any image:

```bash
bash ci/smoke-test.sh devops-agent-testbed:local
```

## Local development

```bash
npm ci
npm run dev     # Vite dev server with HMR
npm run lint    # oxlint
npm run build   # production build into dist/
```

## Stack

React 19, Vite, oxlint, Docker, nginx, GitHub Actions, Trivy, GitHub Container Registry.
