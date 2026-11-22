Status: Phases 1–5 done, Phase 6 round 3 merged — 2026-11-22 — living document

# ENTREPRENEUR — Roadmap

Development runs in phases. Each phase ends with a milestone that is **functional and tested**,
never a pile of untested code. A phase is done only when its "Done when" list is fully true and
`npm run check` is green. Update this file whenever a phase starts, ends or changes scope.

## Phase overview

| Phase | Goal | Status |
|---|---|---|
| 0 — Foundation | Environment, stack decision, docs, structure, economic data models, toolchain | **Done** (2026-11-21) |
| 1 — 3D prototype | Character, camera, home office, street block, interaction, desk computer shell | **Done** (round 1, 2026-11-22): Kenney CC0 office + street, animated founder, lighting, settings menu, 87 FPS measured on the reference iGPU |
| 2 — Economic prototype | Season simulation core, company → product → customers → revenue/expenses, dashboard | **v1 done** (2026-11-22): day-step engine, ledger postings, dashboard in the computer; financing and outsourcing done |
| 3 — Multiplayer prototype | Auth, WebSocket gateway, several humans in one season, sync, reconnection, persistence | **Done** (round 1, 2026-11-22): WebSocket protocol v1 (`/v1/ws`, push updates, idempotent commands, resync, limits) + SQLite persistence (snapshots, command log, rotating backups, recovery); HTTP `/state` + `/command` kept as deprecated fallback; email/password accounts (argon2id, hashed session tokens) added in round 3 |
| 4 — AI competitors | Five AI profiles playing through the same command pipeline | **v1 done** (2026-11-22): rule-based, deterministic, constraint-tested |
| 5 — Seasonal competition | Season lifecycle, registration, human/AI fill, rankings, archive, history | **v1 done** (2026-11-22): 8 seats, rankings + 5 secondary, archive, automatic new season |
| 6 — Complete MVP | Integration, UI polish, events, 3D polish, balancing, robust persistence, onboarding | In progress: Entrepreneur OS, onboarding, SQLite (round 1); balancing, hiring offers, notifications, season end + history, audio, founder looks (round 2). Round 3: AI stand-ins (always 8 companies), riskier AI + cash shocks, email/password accounts, normalised audio. Pending: by-ear audio pass, password reset (needs a mail service) |
| 7 — Release candidate | Test hardening, load and security tests, performance, Windows build, deployment | Planned |

Phases 1 (client only) and 2 (server only) touch disjoint code and can be developed in parallel.

## Phase 0 — Foundation (done)

- Environment inspected (Windows 11, Node 24.19 LTS, git + LFS); Godot 4.7.2 installed from the
  official release with SHA-512 verification.
- Server and database stack compared and decided: Node 24 + TypeScript, SQLite via `node:sqlite`
  (see the ADR in [ARCHITECTURE.md](ARCHITECTURE.md)).
- Documentation: [GDD](GDD.md), [ARCHITECTURE](ARCHITECTURE.md), [ECONOMY_RULES](ECONOMY_RULES.md),
  [MULTIPLAYER](MULTIPLAYER.md), [AI_DESIGN](AI_DESIGN.md), this roadmap,
  [CLAUDE_INSTRUCTIONS](CLAUDE_INSTRUCTIONS.md).
- Repository structure, Git (`main`, LFS for binary assets), TypeScript/vitest toolchain.
- Economic data models: chart of accounts, transaction types, domain types, data and rules files
  with zod schemas; money, ledger, statements, deterministic PRNG and calendar foundations; SQLite
  migrations for the global and season databases; tests.
- Godot project: boot screen, `MoneyFormat`, headless test runner.

Done when: `npm run check` passes (typecheck, server tests, Godot headless tests). ✔

## Phase 1 — 3D prototype (Milestone M1, next)

Goal: prove the 3D presentation feels modern and that business management through the desk
computer is quick to reach. No economy yet.

Work breakdown:
1. **Asset pipeline** — pick one coherent CC0 family (Kenney / Quaternius / KayKit / Poly Haven);
   1 unit = 1 m; import presets; `client/assets/CREDITS.md` with source and licence of every asset;
   binaries through Git LFS.
2. **Player controller** — `CharacterBody3D`; input map (WASD, Shift sprint, E interact, Esc menu,
   mouse look); acceleration and deceleration curves.
3. **Camera rig** — third person, `SpringArm3D` collision, mouse orbit, zoom limits, sensitivity
   setting.
4. **Animation** — idle / walk / run blend by speed, sit, interact.
5. **Environment** — small modern home office (desk, chair, computer, shelves, window, lights) and
   one street block; lighting pass (sun + `WorldEnvironment`, HDRI, SSAO, glow, filmic tonemap).
6. **Interaction system** — reusable `Interactable` component, focus ray, prompt "E — Use computer",
   highlight.
7. **Desk computer** — camera transition to the screen; OS shell (window manager, app launcher,
   notification area); apps Company, Product, Market, Team, Finance, Investors, News, Rankings show an
   explicit "Not connected yet" state. No fake data.
8. **Settings and pause menu** — graphics preset, mouse sensitivity, quit.
9. **Tests** — unit tests for interaction and camera logic; scene integrity; FPS capture.

Done when:
- the character walks, runs and sits with smooth camera collision and zoom;
- the office and street block match the visual identity of the GDD;
- the computer is reachable in under 5 seconds from spawn and its shell opens with a transition;
- 60 FPS at 1080p medium on the reference machine (Ryzen 7 7730U, Radeon Vega iGPU);
- no errors in headless runs; `npm run check` green; assets credited.

## Phase 2 — Economic prototype

- Season state, tick processor in the documented order, command pipeline with zod schemas for the
  13 MVP commands.
- Company creation with capital contribution; SaaS product development and quality; market model
  (segments, logit attraction, conversion, churn); card and invoice revenue with receivables;
  payroll, marketing, hosting and tool expenses; statements and KPIs; valuation v1; events v1.
- Headless season runner (`npm run sim`) for deterministic 24-month runs and calibration batches.
- Financial dashboard in the desk computer. Showing live data needs a connection, so this phase
  introduces a **minimal local protocol** (single client, localhost, no auth) that Phase 3 hardens.

Done when: a 24-month test season is deterministic (same seed ⇒ same ledger hash); ledger invariants
hold on every tick; a scripted player lands inside the calibration targets of ECONOMY_RULES.md;
the dashboard shows live company data.

## Phase 3 — Multiplayer prototype

HTTP auth (argon2id, session tokens), WebSocket gateway with protocol v1, several humans in one
season, command validation and idempotency, snapshots and tick updates, reconnection, persistence
(command write-ahead log, daily snapshots, recovery after restart).

Done when: automated tests run several clients with disconnects, duplicate commands, malformed input
and a server restart in the middle of a season, without divergence or data loss.

## Phase 4 — AI competitors

AI framework and the five profiles of [AI_DESIGN.md](AI_DESIGN.md); guardrails; decision logs;
AI-only batch seasons for balance.

Done when: AI companies never break financial constraints, rarely get commands rejected, behave
recognisably per profile, and AI-only seasons are deterministic.

## Phase 5 — Seasonal competition

Season lifecycle (scheduled → open → running → ended → archived), registration, human/AI
composition, overall and secondary rankings, season conclusion, archive, player history.

Done when: seasons start, run, end and archive automatically; rankings are reproducible from the
ledger; a new season starts with a clean economy while profiles keep their history.

## Phase 6 — Complete MVP

Integrate everything; polish the desk computer UI and the 3D presentation; dynamic events; balancing
passes; backups; onboarding.

## Phase 7 — Release candidate

Automated test hardening, multiplayer load tests (several seasons, 100 concurrent players),
security review (threat model, protocol fuzzing), economic consistency tests, performance
optimisation, Windows export, server deployment (VPS + Caddy + Litestream).

## Risks

| Risk | Mitigation |
|---|---|
| CC0 assets look generic | One coherent asset family, strict palette, lighting pass; optional paid pack decided by the owner |
| Economy imbalance | Calibration targets, headless batch simulations from Phase 2 on |
| Real-time pacing feels slow (150 s per tick in a standard season) | Blitz preset playtests; presets are data-driven |
| `node:sqlite` is a release candidate in Node 24 | Thin `SqlClient` boundary; better-sqlite3 ^12 as a drop-in fallback |
| One host per season limits scale | Per-season database files shard naturally; PostgreSQL for the global DB if several hosts are needed |
| Usage limits during long unattended runs | Small milestones, progress logs, resumable workflows |

## Decision log

| Date | Decision | Reference |
|---|---|---|
| 2026-11-21 | Godot 4.7.2 (standard build), typed GDScript | ARCHITECTURE.md |
| 2026-11-21 | Server Node 24 + TypeScript; SQLite via `node:sqlite`; WebSocket JSON protocol v1 | ARCHITECTURE.md (ADR) |
| 2026-11-21 | The whole game and repository are in English | CLAUDE_INSTRUCTIONS.md |
| 2026-11-21 | 1 tick = 1 game hour; standard season = 24 game months over 30 real days | ECONOMY_RULES.md |
| 2026-11-21 | Commands are applied immediately between ticks, in arrival order | MULTIPLAYER.md |
| 2026-11-21 | The 3D world is client-local in the MVP (no avatar sync) | MULTIPLAYER.md |

## Open decisions for the owner

Defaults apply until the owner decides otherwise.

| Topic | Default |
|---|---|
| Season length and pacing | Standard = 30 real days; blitz = 24 real hours |
| Bankruptcy | One restart with the remaining personal cash; ranked below solvent companies |
| Offline behaviour | Current settings keep running; optional marketing auto-pause later |
| Late join | Not allowed once a season is running |
| Seeing other players in 3D | Not in the MVP (possible shared lobby later) |
| Paid 3D asset pack | No; CC0 only for the MVP |
| Remote Git backup (private repository) | Not created yet |
| Hosting for the first online test | Hetzner CAX11 or CX23 (≈ €6/month) — only when the owner approves |

## Night run 2026-11-22 — what was built and the default decisions

Decided by default (night of 22/11), all reversible:
- The engine steps one game day (24 ticks) at a time; hourly processes of ECONOMY_RULES are
  aggregated per day (`server/src/simulation/season/engine.ts`).
- Transport v1 is HTTP/JSON with 1 s polling on 127.0.0.1 (`server/src/networking/game-server.ts`):
  Node 24 has no built-in WebSocket server and a day-based simulation does not need push. The
  command/state contract is unchanged if WebSocket replaces it.
- Persistence v1 is a versioned JSON snapshot written atomically; the ledger is stored as its
  journal and re-posted on load (`server/src/persistence/season-store.ts`). SQLite stays the
  Phase 6 target.
- Accounts v1: a display name plus a client-generated secret (hashed on the server) reserves a
  human seat for the season; human seats are fixed when the season is created (default 3) and AI
  fills the other 5.
- Financing (equity offers, dilution, bank loans), outsourced development (`SET_OUTSOURCED_DEV_BUDGET`,
  tiered €30/€45 per point, paid daily in cash, skipped when unaffordable), multiplayer load test and the
  Windows export are done (2026-11-22).
- Salary changes (`SET_EMPLOYEE_SALARY`, band 80% of market min to 150% of market max; motivation target 70 ±4 per 10% vs the market reference; a cut costs 10 motivation at once) are done (2026-11-22).

Next steps: animations and settings menu (Phase 1), balancing pass with `npm run sim`, SQLite
persistence, security tests.

## Round 2 — 2026-11-22 (scheduled run)

Three tracks in worktrees, merged on `main`; `npm run check`: 253 server + 179 client tests green.
- **Balancing**: `npm run sim -- --seeds a-b --policy none|idle|competent|top`, scripted benchmark
  players on the real command pipeline, calibration test. Competent player month-24 median MRR
  €26.9k (band €20–60k), best/weakest AI profile factor 2.2, 0 AI bankruptcies; payroll now paid
  partially with daily arrears instead of all-or-nothing. Table in ECONOMY_RULES §28.3.
- **Secondary rankings**: sliding windows of completed months, `n/a` below data/MRR thresholds,
  `display` strings with units.
- **Hiring offers** (`MAKE_HIRE_OFFER`, `WITHDRAW_HIRE_OFFER`): candidates choose among all
  companies' offers after 3 days; `HIRE_CANDIDATE` deprecated (makes an offer at the asking salary).
- **Contracts**: command results carry `type`/`targetId`/`message`; view `rules`, `notifications`
  (+ WS `notification` push), `seasonResult`, `seasonHistory`.
- **UI**: offer flow, rules-driven limits, notification centre with bell, season end modal, Seasons app.
- **Ambience**: Kenney CC0 UI and footstep sounds, procedural office/street ambience with crossfade,
  four audio buses with volume sliders, founder look picker (7 Kenney variants) applied live.

Known gaps: AI never hits a cash crunch (runway floor), scripted top player ≈ €40k MRR (target p95
≥ €150k), competent bot ranks 7.4/8 on average, unfilled human seats leave fewer than 8 companies.

## Round 3 — 2026-11-22 (fixes every open round-2 problem)

`npm run check`: 310 server + 213 client tests green; `npm run net:smoke` passed.
- **Seats**: unclaimed human seats become AI stand-ins when the 14-day registration window closes
  (seats stay open until a first human joins, so a local player is never locked out) → always 8
  companies; view `seats`; clear "season full" message.
- **AI risk**: growth hacker / aggressive competitor run 1–1.5 months of runway; four cash-shock
  events; distress reflex. AI seasons with a cash crunch 71–76 %, AI bankruptcies 0 / 1,600.
- **Bots** (200 seeds): competent month-24 MRR median €34.7k, average rank 4.05 / 8; top p95 €159.7k;
  AI spread ×2.3; Gini of market share ≈ 0.21.
- **Financial management** score continuous (no ties), `n/a` before 3 closed months.
- **Rules** exposed: incorporation fee, minimum capital, loans, outsourcing tiers, seats; the UI no
  longer hard-codes them.
- **Accounts**: email + password (argon2id), 256-bit tokens stored hashed, 30-day sliding expiry,
  lockout and rate limits, Sign in / Create account / Play offline, Sign out in the top bar.
- **Audio**: loudness-normalised with ffmpeg (UI −20, steps −24, ambience −30 LUFS, true peak ≤ −1
  dBTP), footsteps locked to the animation phase, positional pedestrian footsteps.

Remaining: listening test by ear; password reset and email verification (needs a mail service);
1 % low FPS ≈ 40 on the iGPU (average 67–75).

## Round 4 — 2026-11-22 (living city, founders who meet)
- **Time:** 1 game day = 5 real minutes (`ENTREPRENEUR_MS_PER_DAY`, default 300 000), hourly server tick (12.5 s), economy step on the last hour; night 22:00–06:00; day/night cycle in the world driven by the server clock.
- **Founder needs:** energy, physical and mental health on the server (data/world/founder_needs.json); sleeping in bed restores energy but lowers company productivity; gym, park and café effects; exhaustion; HUD bars and productivity line.
- **Shared world:** presence (100 ms), taxis between six districts, local chat (20 m) and private chat, emotes, block/mute; AI founders walk the city as NPCs with daily routines.
- **Relations −100..+100:** friend requests, rivalry, peace; partnership (co-marketing, referral), loans between founders in the ledger, poaching with retention bonus, smear campaign with PR response, price war (countered by a price war back or peace).
- **Computer:** Social app (relations, partnerships, loans, hostile actions, feed) and founder health on the dashboard.
- **City:** six districts (Tech Campus, Downtown, Business District, Park & Sports, Residential, Industrial & Data), homes with bed, places, taxi stands (data/world/city_layout.json).
- Checks: 329 server + 268 client tests; real run with two clients on a local server (each sees the other and five AI founders in presence).
- Open: dedicated price-war parry message; frame-rate measurement of the city on the iGPU; online hosting (owner decision).

## Round 5 — 2026-11-22 (first launch, packaging, visual pass)
- **Welcome page** at launch: create account (strength meter), sign in, play offline as guest; "Where to play": On this PC / Host for friends (LAN address shown) / Join a friend.
- **No more .bat:** the zip ships `server/` (portable `node.exe` + server sources, data, runtime dependencies). The `LocalServer` autoload starts it hidden, saves go to `%APPDATA%\Godot\app_userdata\ENTREPRENEUR\server-data`, and the server exits by itself when the game closes (`ENTREPRENEUR_PARENT_PID`). Build: `npm run build:windows && npm run package:windows -- <zip>`.
- **Visual pass:** HUD health rings (energy, physical, mental), clock with day arc, modals with blurred backdrop and animations, toasts with icons, dashboard KPI tiles with sparklines and deltas, cost donut, founder health and relationships cards.
- Checks: 329 server + 282 client tests; `npm run e2e:welcome` (server auto-start → account creation → world signed in → server stops); packaged zip launched: bundled server started by the game and stopped with it.
- Open: playing over the internet needs port forwarding or a hosted server (owner decision).

## Round 6 — 2026-11-22 (free permanent online city)
- Play online through Tailscale Funnel (`https://entrepreneur.tail9cb88b.ts.net`), verified certificate, accounts only, real-address rate limits; host server kept by a logon task (MULTIPLAYER §16).
- playit.gg tried and dropped: its free plan accepts only Minecraft traffic over TCP.
- Open: the city is offline when the host PC is off; a free always-on host would need a cloud VM (card required).
