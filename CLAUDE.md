# CLAUDE.md — KDEF emotion quiz

Context for AI coding agents (and humans) working in this repo. `AGENTS.md` is a symlink to this file.

## What this is

An adaptive quiz: a player sees a face from the KDEF dataset and picks one of 7 emotions (angry, disgust, fear, happy, neutral, sad, surprise). Several players can play, each with a profile picked from a "Who's playing?" screen; there are no passwords. The quiz adapts per player: **emotions** a player misses come up more often, and angled (half-profile) photos ramp in as the player masters the frontal ones. It trains the emotion, not individual photos, so photos a player missed get no priority. There is also a leaderboard.

- Runs locally with `docker compose up --build` → http://localhost:8080.
- LAN access is on by default: compose publishes `${KDEF_BIND:-0.0.0.0}:${KDEF_PORT:-8080}:8080` and the server's `HOST` defaults to `0.0.0.0`. From another device open `http://<host-LAN-IP>:8080` (`ipconfig getifaddr en0` on macOS; the container cannot see it, so the startup log only shows the container-side bind). The host firewall (macOS Application Firewall, ufw) may need to allow the port. `KDEF_BIND=127.0.0.1` restricts the app to the host; Postgres (55432) is always published on `127.0.0.1` only. `e2e/docker-compose.e2e.yml` replaces `ports` with `!override`, so e2e is unaffected.
- Everything lives in Postgres, including the images. On first startup (empty `images` table) the server loads them from `KDEF_DIR`.
- **KDEF images are licensed for non-commercial research. Never commit them** (`.gitignore` blocks `*.jpg` outside test fixtures). `seed/angles.csv` is metadata only.
- The Plex host (`plex.lan`) is deployed with `scripts/deploy-plex.sh` (compose project `kdef-plex`, port 8088, photos on a read-only NFS mount at `/mnt/brenn`; it never runs sudo or deletes the volume). → [`docs/deploy-plex.md`](docs/deploy-plex.md)
- Public access: `infra/cloudflare` (Terraform, state in the R2 bucket `kdef-terraform-state`) gives the Plex deploy a public hostname through its own Cloudflare Tunnel `kdef-home`, behind a Cloudflare Access email allow-list. The WifiHaven tunnel on the same host is separate and not managed here. `.github/workflows/cloudflare.yml` plans on PRs and applies on merge. → [`infra/cloudflare/README.md`](infra/cloudflare/README.md)
- A Render deploy may come later. Keep config env-driven and do not depend on a filesystem once the images are seeded.

## Layout

| path | what |
|---|---|
| `shared/` | zod schemas for every API request/response: **the** contract. The server validates with them; the SPA parses with them. |
| `server/` | Node 22, Fastify 5, Kysely + `pg`. `src/app.ts` builds the app from injected deps (`db`, `clock`, `rng`). |
| `web/` | React 18, Vite, TypeScript, Tailwind 3, @tanstack/react-query 5, react-router 7. |
| `db/migrations/` | `V<n>__<name>.sql`, applied at boot by `server/src/db/migrate.ts`. |
| `seed/` | `angles.csv` (`emotion,filename,angle`), a camera-angle manifest produced by `scripts/classify-angles.sh` (MediaPipe FaceMesh yaw, run in Docker). `half_left` = the face is turned toward the image's left (the nose points at the left edge); `half_right` = toward the image's right; `frontal` = the photo with the smallest |yaw| of the three per subject and emotion (and clearly near zero); `unknown` = not confidently labelled. Read at first startup by `server/src/seed/`, which treats it as the expected inventory: a manifest entry with no file fails seeding (nothing is inserted). `SEED_MANIFEST` overrides the path, e.g. for fixture sets. |
| `infra/cloudflare/` | Terraform for the Cloudflare Tunnel, DNS record and Access app in front of the Plex deploy. |
| `docker/`, `docker-compose.yml` | Image and local stack (Postgres on host port 55432). |

## Running

```
npm install && npm run hooks:install
npm run db:up                      # postgres on localhost:55432
cp .env.example .env
npm run dev -w server              # API on :8080
npm run dev -w web                 # SPA on :5173 (all interfaces, so http://<LAN-IP>:5173 works), proxies /api
npm run dev -w web -- --host 127.0.0.1  # same, loopback only (use on untrusted networks: the dev server and its /api proxy are otherwise reachable by anyone on the network)
VITE_MOCK_API=true npm run dev -w web  # SPA on :5173 against in-memory MSW mocks, no server needed
npm run reseed -w server           # re-read KDEF_DIR and upsert images (ids kept, nothing deleted)
npm test                           # server feature tests (real Postgres) + web tests
npm run lint && npm run typecheck && npm run format:check
npm run e2e                        # Playwright smoke test against the real Docker image (see below)
```

Mock mode (`VITE_MOCK_API=true`) is an explicit opt-in: it is never enabled automatically, and the nav shows a "Mock API" badge while it is on. The handlers in `web/src/mocks/mockApi.ts` are also what the web tests run against (MSW in Vitest).

`npm run e2e` (`e2e/run.sh`) builds the image and starts it under its own compose project `kdef-e2e` (`e2e/docker-compose.e2e.yml`: app on :18080, no db port published, synthetic fixtures from `e2e/fixtures/`), runs `e2e/smoke.spec.ts` with Playwright/chromium, then always runs `compose down -v`. It does not touch a dev stack on 8080/55432. Needs `npx playwright install chromium` once.

Check that Docker responds before running docker commands in an agent session. `docker info` should answer within about 2s; if Docker Desktop is wedged, docker commands hang instead of failing.

## Rules

Each rule has a short detail file under `docs/process/`.

- **TDD.** Write the failing test first. Autonomous or spawned sessions commit the failing test as its own commit, so red→green shows in history. → [`tdd.md`](docs/process/tdd.md)
- **Testing.** Feature tests go through the real stack: `app.inject` → routes → Kysely → a real, freshly-migrated Postgres (`server/test/helpers/testApp.ts`). Never mock the DB, clock or RNG; inject `TestClock` and `seededRng`. No `sleep`-waits. Unit tests are for pure logic (the adaptive picker, stats math). → [`testing.md`](docs/process/testing.md)
- **Injected time and randomness.** Server code never calls `Date.now()`, `new Date()` or `Math.random()`; ESLint enforces this. Use `Clock` (`server/src/clock.ts`) and `Rng` (`server/src/rng.ts`).
- **No dark-by-default.** Missing or invalid required config crashes boot and lists every problem at once (`server/src/config.ts`). A missing value is never a silent disable switch; optional behaviour gets an explicit, logged flag (e.g. `SERVE_SPA`). An empty image table with no readable `KDEF_DIR` is a boot failure, not an empty quiz. → [`no-dark-by-default.md`](docs/process/no-dark-by-default.md)
- **Single source of truth.** Each quantity or decision is computed in exactly one place, and everything else calls it:
  - API shapes are defined once in `shared/`.
  - Emotion names come from `EMOTIONS`.
  - Accuracy, confusion and leaderboard numbers come from one stats module, derived from `questions` and never kept as counters.
  - Adaptive tuning constants live in one config module, with a comment each.

  → [`single-source-of-truth.md`](docs/process/single-source-of-truth.md)
- **Migrations are immutable.** Never edit, rename or delete a merged migration; add `V<n+1>__…`. The runner refuses to start on a checksum mismatch, and CI checks this against the merge base. → [`migrations.md`](docs/process/migrations.md)
- **Loading states.** A pending query shows a spinner or skeleton, never a real-looking value (`0`, "0%", an empty chart). Every data view distinguishes loading, error and loaded. → [`loading-states.md`](docs/process/loading-states.md)
- **Never leak the answer.** Image URLs are opaque UUIDs. The emotion is revealed only by the answer response, and the adaptive pick happens server-side.
- **Verify and cite.** When stating a constant, a behaviour or a schema fact, cite the file that defines it; don't cite a comment or rely on memory. If you can't verify it, say so. → [`verify-and-cite.md`](docs/process/verify-and-cite.md)
- **TODOs link issues.** Use `TODO(#123): …` only; `.github/scripts/check-todos.sh` rejects bare markers.
- **Branch diffs use the merge base.** Write `origin/main...HEAD` (three dots), never two. → [`branch-diff-checks.md`](docs/process/branch-diff-checks.md)
- **Worktrees for spawned work.** Agents that edit files work in `.claude/worktrees/<slug>` on a branch cut from `origin/main`, and never touch the top-level checkout. → [`worktree-isolation.md`](docs/process/worktree-isolation.md)
- **Independent PR review.** Every PR gets a review pass by a separate agent using [`docs/pr-review-checklist.md`](docs/pr-review-checklist.md). It is posted as a marked PR comment and re-run on each push. Merge once CI is green and the latest review has no open BLOCKER. Merges are squash merges.
- **Declarative config.** Branch protection lives in `scripts/branch-protection.sh`, and CI in `.github/workflows/`. Change the script and re-run it; don't click in the settings UI.

## CI

`.github/workflows/ci.yml` runs lint/format/TODO checks, server typecheck + tests (with a Postgres service), web tests + build, the migration immutability check, the Docker build and the `e2e` job (`npm run e2e` with Playwright chromium; the report is uploaded on failure). An aggregator job named **`CI`** is the single required check.
