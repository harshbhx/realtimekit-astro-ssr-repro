# realtimekit-astro-ssr-repro

Minimal reproduction for [cloudflare/realtimekit-ui#37](https://github.com/cloudflare/realtimekit-ui/issues/37):
`@cloudflare/realtimekit-react-ui` crashes with `ERR_UNSUPPORTED_DIR_IMPORT` when Astro server-renders a component that imports it.
It also shows the same project working once the script from [PR #192](https://github.com/cloudflare/realtimekit-ui/pull/192) has been applied to the installed package.

## TL;DR

- **Problem:** `import '@cloudflare/realtimekit-react-ui'` fails under plain Node ESM. Astro hits this when a page uses `client:load` (the component is rendered on the server).
- **Cause:** the published `dist/es` has relative imports without a file extension (`export * from './components'`), which Node's ESM loader does not resolve.
- **Workaround:** `client:only="react"` skips server rendering and works.
- **Fix under review:** [PR #192](https://github.com/cloudflare/realtimekit-ui/pull/192) rewrites those specifiers after the build.

## Reproduce with one command

```bash
git clone https://github.com/harshbhx/realtimekit-astro-ssr-repro
cd realtimekit-astro-ssr-repro
npm ci && ./scripts/check.sh expect-fail
```

`check.sh` builds the project, starts the production server, requests two pages and prints the result. You can also just open the [Actions tab](https://github.com/harshbhx/realtimekit-astro-ssr-repro/actions): the workflow runs everything below, and nothing needs to be installed locally.

## What the project is

A bare Astro app with the React integration and the Node adapter (`output: 'server'`). One React component renders `<RtkMeeting mode="fill" />`, used on two pages:

| Page | Directive | Server renders the React tree? |
|---|---|---|
| `/` ([`src/pages/index.astro`](src/pages/index.astro)) | `client:load` | yes |
| `/only` ([`src/pages/only.astro`](src/pages/only.astro)) | `client:only="react"` | no |

Versions are pinned in `package.json` and `package-lock.json`:

| Package | Version |
|---|---|
| `@cloudflare/realtimekit-react-ui` | 2.1.0 |
| `astro` | 4.16.18 |
| `@astrojs/react` | 3.6.3 |
| `@astrojs/node` | 8.3.4 |
| `react` / `react-dom` | 18.3.1 |
| Node | 22 (the Actions runs used 22.23.5) |

Astro 4.16.18 is the version from the original report. The workflow also runs everything against the latest Astro, `@astrojs/react` and `@astrojs/node` (Astro 7.4.13, `@astrojs/react` 7.1.9, `@astrojs/node` 11.1.14 when the run below was made). The package under test is 2.1.0 in both.

## Expected vs actual

**Expected:** `GET /` returns 200 with the server-rendered `<rtk-meeting>` element, like the `client:only` page does.

**Actual** (without the fix):

```
GET /      (client:load)         -> HTTP 500
GET /only  (client:only="react") -> HTTP 200
Error [ERR_UNSUPPORTED_DIR_IMPORT]: Directory import '.../node_modules/@cloudflare/realtimekit-react-ui/dist/es/components'
is not supported resolving ES modules imported from '.../realtimekit-react-ui/dist/es/index.js'
```

`astro build` itself exits 0 here, because the failing import only runs when the page is rendered. The error shows up on the request.

## Root cause

The package's `exports["."].import` points at `dist/es/index.js`. In 2.1.0 that file contains:

```js
export * from './components';
```

Bundlers resolve `./components` to `./components/index.js`. Node's ESM loader does not guess extensions or directory indexes, so loading the package straight from Node throws. With `client:load` Astro renders the component on the server, and in these runs that goes through Node's own ESM loader, so that is where it breaks.

There are 10 such extensionless relative specifiers in `dist/es` of 2.1.0 (`index.js`, `components/index.js` and files under `components/stencil-generated/`). You can check this without Astro:

```bash
npm i @cloudflare/realtimekit-react-ui@2.1.0 react@18 react-dom@18
node --input-type=module -e "await import('@cloudflare/realtimekit-react-ui')"
# Error [ERR_UNSUPPORTED_DIR_IMPORT]: Directory import '.../dist/es/components' is not supported ...
```

The workflow logs show the same plain Node failure in the "plain Node import" step before Astro is involved.

## The workaround: `client:only="react"`

With `client:only="react"` Astro does not render the component on the server, so Node never loads the package and `/only` returns 200. The component is then only rendered in the browser, so you lose server-rendered HTML for it.

## With the PR #192 script applied

[`scripts/apply-fix.sh`](scripts/apply-fix.sh) downloads `scripts/fix-esm-imports.js` from the head commit of PR #192 (`7de7fa4`, pinned by SHA) and runs it on the installed `node_modules/@cloudflare/realtimekit-react-ui/dist/es`. Nothing in this repository changes. The script adds `.js` or `/index.js` to the relative specifiers.

```bash
npm ci && ./scripts/apply-fix.sh && ./scripts/check.sh expect-pass
```

Result, as shown in the workflow:

```
import OK, 158 exports
GET /      (client:load)         -> HTTP 200   (response HTML contains <rtk-meeting>)
GET /only  (client:only="react") -> HTTP 200
```

## The workflow

[`.github/workflows/repro.yml`](.github/workflows/repro.yml) has two jobs, each run for the pinned and the latest Astro stack (four runs in total):

| Job | Passes when |
|---|---|
| `bug reproduces` | the failure happens exactly as described above. A green check here means the bug is **reproduced**, not that the package works. |
| `works with PR #192 script` | the same project passes after the PR's script is applied. |

If `bug reproduces` ever turns red, the package or the toolchain has changed (for example the bug is fixed in a new release) and this README needs updating. Each run uploads its logs and the response bodies as artifacts and writes a small table to the job summary.

A run from when this README was written: [Actions run 46471372350](https://github.com/harshbhx/realtimekit-astro-ssr-repro/actions/runs/46471372350), all four jobs green.

## What was NOT tested

- Only the published `2.1.0` is covered by this workflow. The earlier 1.0.3 behaviour was seen in a separate throwaway run, not in this repository.
- Only `output: 'server'` with `@astrojs/node`, a production build and `node dist/server/entry.mjs`. Other adapters (for example Cloudflare, Vercel) and `astro dev` are not covered by this workflow.
- Only React 18.3.1 and Node 22. No React 19, no other Node versions, no Windows or macOS.
- Nothing runs in a real browser. "Works" means the server returns 200 and the HTML contains `<rtk-meeting>`. It does not mean the meeting UI loads or that a call can be joined.
- The fix is the script from the PR applied to the installed package. It does not test a build of the PR's branch, and says nothing about whether the script is the right long-term fix.
- I did not verify other consumers (Next.js, Remix, plain Node) beyond the plain `node --input-type=module` import shown above.

## Links

- Issue: [cloudflare/realtimekit-ui#37](https://github.com/cloudflare/realtimekit-ui/issues/37)
- PR: [cloudflare/realtimekit-ui#192](https://github.com/cloudflare/realtimekit-ui/pull/192)
