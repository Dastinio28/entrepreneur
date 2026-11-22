Status: Phase 0 — 2026-11-21 — living document

# ENTREPRENEUR — Architecture

Related: [GDD.md](GDD.md), [MULTIPLAYER.md](MULTIPLAYER.md), [AI_DESIGN.md](AI_DESIGN.md), [ECONOMY_RULES.md](ECONOMY_RULES.md).

## 1. Overview

```mermaid
flowchart LR
    subgraph Client["Godot 4.7.2 client (presentation only)"]
        UI[Desk computer UI]
        GS[GameState view store]
        NET[Net autoload]
        W3D[3D world, client-local]
        UI --> GS
        NET --> GS
        W3D -.-> UI
    end
    NET <-->|wss, JSON frames, protocol v1| GW
    subgraph Server["Node.js 24 + TypeScript server"]
        GW[Gateway] --> SES[Sessions]
        SES --> SM[Season manager]
        SM --> RT
        subgraph RT["Season runtime (one per running season)"]
            SIM[Simulation core]
            CP[Command pipeline]
            AI[AI agents]
            SCH[Scheduler]
            SCH --> SIM
            AI --> CP
            CP --> SIM
        end
        RT --> PER[Persistence]
        SM --> PER
        SES --> PER
    end
    PER --> GDB[(global.sqlite)]
    PER --> SDB[(seasons/season id.sqlite)]
```

The client renders and sends intents. The server owns every economic fact, validates every command, runs the clock and persists the world. Phase 0 builds foundations only: shared contracts, the pure finance core, the Godot project skeleton, tests and documents. No server process and no gameplay loop exist yet.

## 2. ADR-001: Server and database stack

Status: accepted, 2026-11-21.

### 2.1 Context

Requirements that drive the choice: a persistent real-time simulation with a fixed-timestep tick, an authoritative server, deterministic replay, atomic persistence with recovery after restart, secure authentication, a Godot 4 client over WebSocket, development on Windows without Docker, a solo developer working mostly with AI agents, and a near-zero running cost for an alpha.

### 2.2 Options and scores

Scores are 1–5, higher is better. Criteria order: persistent simulation (Sim), database (DB), networking (Net), security (Sec), cost, scalability (Scale), AI-development velocity (AI dev), testability (Test), Windows friction (Win; 5 = no friction).

| Option | Sim | DB | Net | Sec | Cost | Scale | AI dev | Test | Win | Total |
|---|---|---|---|---|---|---|---|---|---|---|
| A1 Headless Godot + godot-sqlite | 4 | 3 | 4 | 2 | 5 | 2 | 3 | 3 | 5 | 31 |
| A2 Headless Godot + PostgreSQL | 3 | 3 | 4 | 2 | 4 | 3 | 2 | 3 | 3 | 27 |
| C1 TypeScript + PostgreSQL | 5 | 5 | 4 | 4 | 3 | 5 | 4 | 4 | 3 | 37 |
| **C2 TypeScript + SQLite** | 5 | 4 | 4 | 4 | 5 | 3 | 5 | 5 | 5 | **40** |
| C3 Python | 4 | 4 | 3 | 3 | 4 | 2 | 3 | 3 | 2 | 28 |

Options B1–B4 were assessed qualitatively. The web verification for these four was interrupted: the statements below come from internal knowledge, are **not web-verified**, and must be re-checked before any revisit.

| Option | Assessment (not web-verified) |
|---|---|
| B1 Nakama | Mature game backend with a Godot client, accounts, matches, storage. The open-source edition runs as a single node. Authoritative matches live in memory and are not automatically recovered after a restart; a long-running economic simulation would need its own snapshot and recovery layer on top. Operations require Docker and CockroachDB or PostgreSQL, which adds friction on Windows and cost. |
| B2 SpacetimeDB | Server logic runs inside the database, which is attractive for persistent worlds. The licence is BSL, which constrains future commercial use, and there is no GDScript SDK. Deterministic replay and the custom ledger rules would have to fit its module model. |
| B3 Colyseus | Node.js room framework with good WebSocket handling and state sync. No maintained Godot 4 SDK; persistence and recovery are left to the developer, so it saves little over a plain WebSocket server. |
| B4 BaaS (Firebase, Supabase, PocketBase, PlayFab) | Good for accounts and storage. None provides a persistent server-side tick loop; economy logic would live in functions or a separate server, and per-operation pricing is poorly suited to a continuous simulation. |

Key facts behind the A and C scores:

- Headless Godot has no password key-derivation function in its Crypto class, floating-point determinism is not guaranteed across Windows and Linux builds, there is no maintained PostgreSQL driver, and it scales weakly.
- Node 24 runs TypeScript natively, ships `node:sqlite` and `node:crypto` with argon2id, and gives strict typing shared with the data schemas (zod).
- PostgreSQL on Windows without Docker is awkward (PGlite is single-connection, embedded-postgres is beta). SQLite in WAL mode with `synchronous=FULL` is sufficient for one host.
- Python has weaker static typing and the GIL limits concurrency.

### 2.3 Decision

**C2: Node.js 24 LTS + TypeScript (native type stripping, `tsc --noEmit` for checking) + SQLite through built-in `node:sqlite`.** Transport: WebSocket (`ws`) with JSON text frames, protocol v1. Validation: zod 4. Auth: email and password with argon2id (`node:crypto`), opaque session tokens. Tests: vitest and fast-check; custom headless GDScript runner for the client. TLS is terminated by Caddy in production.

Database layout: one global database (accounts, sessions, profiles, stats, seasons index, results) and one database file per season (command log, snapshots, ledger, projections). A thin `SqlClient` layer isolates SQL from the rest of the server so that better-sqlite3 (^12) or PostgreSQL adapters can be added later.

### 2.4 Consequences

- One language and one type system across server, shared contracts and tests; AI agents produce and verify code quickly.
- No external services needed in development: no Docker, no database server.
- Per-season database files give clean isolation, trivial archiving and independent backups.
- A single Node process per host runs several seasons; scaling out means one process per set of seasons, not shared mutable state.
- The Godot client cannot import server types: contracts are mirrored through the protocol, the welcome message and later generated constants (section 6).
- `node:sqlite` is a young built-in API; it is hidden behind `SqlClient` to limit exposure.
- Determinism is guaranteed for the same server build and ruleset version, not across Node major versions (section 9).

### 2.5 Costs

Nothing is purchased in Phase 0. Alpha hosting later: one small VPS (Hetzner CAX11 €5.99/month or CX23 €5.49/month excluding VAT), Caddy (free), a domain (about €10/year), Litestream backups (free software, storage cost negligible): about €6–8 per month in total.

### 2.6 Revisit triggers

- The global database must be shared by several server hosts: move it to PostgreSQL (the `SqlClient` adapter).
- Sustained tick processing above budget (section 14) after optimization, or write contention across seasons.
- `node:sqlite` proves unstable: switch to better-sqlite3 behind `SqlClient`.
- Player volume requires several hosts or regions.
- A new facts check on B1–B4 shows a materially different picture.

## 3. Repository layout and dependency rules

```
ENTREPRENEUR/
  client/            Godot project (res://), presentation only
    project.godot  icon.svg
    scenes/ boot/ world/ player/ ui/
    scripts/ core/ net/ ui/ world/ player/ boot/
    assets/ models/ textures/ materials/ fonts/ audio/ ui/ hdri/
    tests/ run_tests.gd  unit/test_*.gd
  server/src/
    simulation/  pure deterministic core: finance/ random/ time/ (market/, products/, people/ later)
    gameplay/    commands, validation, AI agents, season orchestration
    networking/  WebSocket gateway, protocol codecs, sessions
    persistence/ SqlClient, migrations/{global,season}/, repositories, snapshot store
  shared/
    models/      TypeScript domain types (no logic)
    schemas/     zod schemas: data/ and protocol/
    constants/   stable ids and codes
    rules/       global economy rules (JSON, versioned)
  data/          industries/ products/ employees/ events/ competitors/ ai_profiles/ investors/
  tests/         finance/ simulation/ multiplayer/ ai/ persistence/ seasons/
  docs/          GDD ARCHITECTURE ECONOMY_RULES MULTIPLAYER AI_DESIGN ROADMAP CLAUDE_INSTRUCTIONS
  tools/         godot.mjs (Godot launcher); codegen later
  var/           runtime data, gitignored (local databases, logs)
```

Dependency rules:

```mermaid
flowchart TD
    NW[networking] --> GP[gameplay]
    PR[persistence] --> GP
    NW --> SIM
    PR --> SIM
    GP --> SIM[simulation]
    GP --> SH
    SIM --> SH[shared]
    NW --> SH
    PR --> SH
    CL[Godot client] -.protocol only.-> NW
```

- `simulation` imports only `shared/` and itself. It performs no I/O and does not read `Date` or `Math.random`.
- `gameplay` imports `simulation` and `shared/`.
- `networking` and `persistence` import `gameplay`, `simulation` and `shared/`; never the reverse.
- `networking` and `persistence` do not import each other; the season manager composes them.
- The client depends only on the network protocol and, later, generated constants.
- `data/` is read through `shared/schemas`; code never reads data files without schema validation.

## 4. Client architecture

- **Phase 0:** `project.godot` (name ENTREPRENEUR, version 0.0.1, main scene `res://scenes/boot/boot.tscn`, Forward+, base 1920×1080, stretch `canvas_items`/`expand`, window 1600×900, MSAA 3D 2×, V-Sync on); boot screen; `MoneyFormat` utility (`class_name`) with tests; headless test runner `res://tests/run_tests.gd` (extends `SceneTree`, runs `res://tests/unit/test_*.gd` methods prefixed `test_`, exits non-zero on failure) and a test that every script parses and every scene instantiates.
- **Scenes:** `boot`, `world` (home office and street block), `player` (character and camera), `ui` (desk computer OS shell and apps).
- **Planned autoloads:** `Net` (WebSocketPeer client: connection, envelopes, reconnection), `GameState` (read-only view store fed by network messages), `Settings` (keybindings, UI scale, accessibility).
- **Presentation only.** The client holds no economic rules, computes no balances, and never mutates economic state. It formats and displays what the server sends. Derived display values (a percentage, a trend arrow) are computed from server numbers purely for display.
- **Data flow:** `Net` receives a message → decodes JSON → updates `GameState` → `GameState` emits signals → UI redraws. User actions flow the other way: UI → `Net.send_command()` → server. The UI reads state only from `GameState`.
- **Desk computer UI:** window manager, app launcher, notification area; apps Company, Product, Market, Team, Finance, Investors, News, Rankings. Any key decision is within two clicks of the home screen.
- **3D world** is client-local in the MVP; no avatar synchronization.
- **Conventions:** typed GDScript (`var x: int`, `-> void`), snake_case files, PascalCase `class_name`, tabs. UI strings centralized. Money formatted by `MoneyFormat` (`€10,000.00`, `-€1,234.56`).
- **Client tests:** inside `res://tests`; run with `npm run client:test` (which calls `node tools/godot.mjs`).

## 5. Server architecture

### 5.1 Layers and modules

| Module | Responsibility |
|---|---|
| `simulation/finance` | Ledger, journal validation, money arithmetic (integer cents, rounding half to even, largest-remainder split), statements |
| `simulation/random` | Seeded PRNG streams, derivation of named streams from the season seed |
| `simulation/time` | Tick and calendar arithmetic |
| `simulation/market`, `products`, `people` (later) | Customer attraction, product development, employees and candidates |
| `gameplay` | Command catalog, validation pipeline, command handlers, AI agents, season orchestration, rankings |
| `networking` | `ws` gateway, protocol codecs (zod), session and connection handling, rate limiting, view builders for outgoing messages |
| `persistence` | `SqlClient`, migrations, repositories, command log, snapshot store, backups |

### 5.2 Tick scheduler

The scheduler (a gameplay-layer service injected with a clock) computes `targetTick = floor((now − startedAt) / msPerTick)` capped at the season end, and advances the simulation until the current tick equals the target. After downtime it catches up in bounded batches so the process stays responsive and clients are not flooded. The only wall-clock read is in the scheduler's injected clock; the simulation receives ticks as numbers. The `test` preset has no clock: ticks are advanced programmatically.

Processing order for tick T:

1. Hourly processes: marketing spend, lead generation, conversions, sales pipeline.
2. At hour 0, daily processes: churn, payroll accrual, development progress, motivation, recruitment pool refresh, event triggers and expiry.
3. At day 1 hour 0, monthly processes: subscription billing, payroll payment, AP payments, loan payments, AR collections and write-offs, offer expiry, monthly KPI snapshot.
4. Yearly: income tax.
5. Metrics, valuation, daily ranking snapshot.
6. AI agents whose review hour matches decide and submit commands.

### 5.3 Command pipeline

```mermaid
flowchart LR
    IN[Command in] --> Z[Schema: zod]
    Z --> AU[Authorization: actor owns target]
    AU --> BV[Business validation on current state]
    BV --> WAL[Append to command log]
    WAL --> EX[Execute]
    EX --> JE[Journal entries and domain events]
    JE --> RES[Result: accepted or rejected with code]
```

Commands (human and AI, `source: human|ai`) are applied immediately between ticks in server arrival order, each stamped with `appliedAfterTick` and a season-wide sequence number. The pipeline is idempotent by command id. The write-ahead rule: an accepted command is appended to the `commands` table before it is applied.

### 5.4 Multi-season hosting

A season manager holds a registry of season runtimes. Each runtime owns its state, RNG streams, scheduler timer, AI agents and its season database handle. Runtimes share nothing mutable. The manager creates seasons, opens registration, starts them, ends them and archives results into the global database. On boot it scans non-archived seasons and recovers each (section 7.4).

### 5.5 Configuration

Environment variables with a zod-validated config object: port, data directory (`var/` by default), TLS and proxy settings, log level, secrets (never in the repository), season preset defaults. Rules and catalogs are read from `shared/rules/` and `data/` at boot and validated. The ruleset version is recorded in each season.

## 6. Shared contracts

| Folder | Content |
|---|---|
| `shared/models/` | TypeScript domain types (Season, Participant, Company, Product, Employee, Command, JournalEntry, and others; no logic) |
| `shared/schemas/` | zod schemas: `data/` for data and rules files, `protocol/` for messages |
| `shared/constants/` | Stable ids and codes as `as const` arrays and unions (accounts, transaction types, command types, catalog ids) |
| `shared/rules/` | Versioned global economy rules in JSON (for example `season_presets.json`) |

The GDScript client cannot import these. In the MVP it receives the catalog data it needs (segment names, role names, product limits, display strings keyed by id) in the `welcome` message, and the server remains the source of truth. A code generator in `tools/` will later emit GDScript constants from `shared/constants/` to avoid drift; until then, a client test compares the ids it hardcodes against those in the welcome fixture.

## 7. Persistence

### 7.1 Databases

- `var/global.sqlite`: users, sessions, player_profiles, player_stats, achievements, seasons, season_participants, season_results, schema_migrations.
- `var/seasons/<seasonId>.sqlite`: season_meta, commands (write-ahead log), snapshots (tick, schemaVersion, rulesetVersion, serverBuild, stateJson, checksum), journal_entries, journal_lines, companies, products, employees, segment_states, events_log, rankings_daily, schema_migrations.

Pragmas: WAL, `synchronous=FULL`, `foreign_keys=ON`. Money columns are INTEGER with CHECK constraints (non-negative where applicable; journal lines have exactly one of debit or credit positive).

### 7.2 Write path

1. A command is validated.
2. If accepted, it is appended to `commands` (one transaction) and then applied to memory state.
3. Ledger rows and projections are written with the snapshot, in ONE transaction per snapshot, up to that tick.
4. Snapshots are taken every game day and on shutdown.

### 7.3 Snapshots and versioning

A snapshot stores the full simulation state as JSON with `schemaVersion`, `rulesetVersion`, `serverBuild` and a checksum. Snapshot format changes ship with a forward migration. Database schema changes ship as numbered migrations in `server/src/persistence/migrations/{global,season}/`, recorded in `schema_migrations`.

### 7.4 Recovery procedure

```mermaid
flowchart TD
    A[Server starts] --> B[List non-archived seasons]
    B --> C[Open season DB, check integrity and checksum of latest snapshot]
    C --> D[Load latest valid snapshot, migrate if needed]
    D --> E[Replay logged commands after the snapshot at their recorded positions]
    E --> F[Scheduler catches up to the wall-clock target tick in bounded batches]
    F --> G[Open gateway, accept reconnections]
```

If the latest snapshot fails its checksum, the previous one is used and more commands are replayed; the failure is logged. Replaying logged commands at the same positions reproduces the season exactly.

### 7.5 Backups

Alpha: Litestream replicates each SQLite file to object storage continuously. Alternative without extra software: the SQLite backup API (`VACUUM INTO` or the backup interface) on a schedule, written to a separate directory. Both are tested by restoring into a fresh directory and running recovery.

## 8. Determinism strategy

- Fixed timestep: 1 tick = 1 game hour. No wall-clock reads and no `Math.random()` in `simulation` or agents.
- Seeded PRNG streams derived from the season seed by name: for example `market`, `events`, `candidates`, `ai:<participantId>`. A stream's sequence does not depend on how many draws other streams made.
- Entity ids from per-season counters (`person_1`, `company_3`, `product_2`, `employee_17`, `je_1042`), never random.
- Integer arithmetic for stored values; BigInt where intermediates may exceed 2^53; floats only transiently inside behavioural formulas and always quantized before storage or comparison.
- Stable iteration order: ordered arrays or maps keyed by ids sorted before iteration.
- Commands are applied in arrival order with sequence numbers; replay reproduces the state.
- Guarantee scope: same server build and ruleset version (V8 math is platform-independent for a given Node version). A test runs a season twice and compares a state hash per day.

## 9. Security model

- **Authoritative server.** The client sends commands only. State changes happen only through the pipeline.
- **Validation.** Every inbound frame is size-checked and parsed with a zod schema; every command passes schema, authorization (the actor owns the target) and business validation.
- **Authentication.** Email and password; argon2id (`node:crypto`, 19 MiB, 2 passes, per-user 16-byte salt); opaque 256-bit session tokens, stored only as SHA-256 hashes; tokens expire after 30 days without use (sliding) and are revoked on logout. **Status: implemented in round 3** (`server/src/auth/`, tables `users`, `sessions`, `account_seats`; endpoints and parameters in MULTIPLAYER.md section 3.3). A legacy name + secret login remains for local single-player behind `ENTREPRENEUR_LEGACY_LOGIN` (default on, off on a shared server). Open: email verification and password reset (need a mail service), per-IP limits behind a proxy.
- **Transport.** TLS terminated by Caddy on a real domain (wss). Plain ws is for local development only.
- **Rate limits.** Per-connection token buckets on messages and commands, per-IP and per-account limits on auth attempts (account lock after 5 wrong passwords), with disconnection on abuse (numbers in MULTIPLAYER.md). Implemented.
- **Secrets.** Read from environment or a local untracked file; never committed; never logged.
- **Admin tooling.** Command-line tools run on the host, not exposed over the network: create, start and end seasons, inspect state, revoke sessions, restore backups.
- **Audit trail.** The command log records every accepted command with actor, source, tick and sequence; rejected commands are logged with code for abuse detection.
- **Data minimization.** Competitors' private data never leaves the server (visibility rules in MULTIPLAYER.md).

## 10. Testing strategy

| Level | Tooling | Scope |
|---|---|---|
| Unit | vitest | Money arithmetic, ledger validation, PRNG, calendar, pure formulas |
| Property | fast-check | Largest-remainder split, balanced entries, rounding, command pipeline invariants, AI guardrails |
| Integration | vitest | Season runtime with in-memory or temp-file SQLite; recovery replay equals uninterrupted run |
| Multi-client | vitest + `ws` | Several simulated clients against a real gateway (Phase 3) |
| Client | headless Godot (`npm run client:test`) | `MoneyFormat`, scene instantiation, script parsing, later interaction and camera logic |
| Batch simulations | scripted runs of the `test` preset | AI-only seasons for balance and fairness |
| CI | later | `npm run check` on each push |

Commands: `npm run typecheck`, `npm test`, `npx vitest run tests/<folder>`, `npm run client:test`, `npm run check` (all). Test folders: `tests/finance`, `simulation`, `multiplayer`, `ai`, `persistence`, `seasons`.

## 11. Build and run on Windows

- Node 24.19.0 runs `.ts` files directly (stable type stripping). Installed dev dependencies: typescript 7.0.2, vitest 5.1.1, zod 4.6.7, fast-check 4.10.3, @types/node 24. Nothing else is installed without a decision recorded here.
- Godot 4.7.2 standard is at `C:\Users\dasta\AppData\Local\Programs\Godot\4.7.2\`. Always launch it through `node tools/godot.mjs <args>`, which uses the console build for `--headless`.
- `npm run typecheck`, `npm test`, `npx vitest run tests/<folder>`, `npm run client:test`, `npm run check`.
- Runtime data lives in `var/` (gitignored).

## 12. Deployment plan (later)

Alpha: one small VPS, Node process under a service manager, Caddy as reverse proxy with automatic TLS on a real domain, Litestream backups, restart on failure. Nothing is bought during Phase 0. Release process, monitoring and updates are specified in Phase 7.

## 13. Performance budgets

| Item | Budget |
|---|---|
| Tick processing | under 50 ms per season (8 participants, MVP content) |
| Snapshot size | under 1 MB per season-day |
| Snapshot write | within one transaction, short enough not to delay the next tick (target under 200 ms) |
| Client frame rate | 60 FPS at 1080p, medium settings, on the reference integrated GPU (Ryzen 7 7730U, Radeon Vega, 16 GB RAM) |
| Reconnect to fresh snapshot | under 2 seconds on a normal connection |

Catch-up after downtime is bounded per batch so the event loop yields.

## 14. Coding conventions

- **TypeScript:** ES modules; relative imports with the `.ts` extension; `import type` for types; no `enum`, no `namespace`, no constructor parameter properties (use `as const` and union types); kebab-case file names; named exports only; strict mode. The simulation is pure: no I/O, no `Date`, no `Math.random`.
- **GDScript:** typed, snake_case files, PascalCase `class_name`, tabs.
- **JSON:** camelCase keys; catalog ids snake_case (`small_business`); data file names snake_case.
- **Ids:** runtime entity ids are deterministic strings `<kind>_<n>`; client command ids are UUID strings.
- **Suffixes:** money `…Cents`, basis points `…Bp`, parts per million `…Ppm`, milli-units `…Milli`, ticks `…Tick`.
- **Numbers:** money is an integer in cents (type `Cents`, safe integer); ratios in basis points; rounding half to even; splits by largest remainder (ties to the lowest index).
- **Files:** small, one responsibility each. Fictional names only. All text in English.

## 15. Implementation status (2026-11-22, build round 1)

**Season engine.** `server/src/simulation/season/engine.ts` is a facade; the logic is split by responsibility, each
file under about 150 lines: `season-setup` (createSeason), `command-parser`, `command-types`, `commands`,
`commands-company`, `commands-team`, `commands-finance`, `season-clock` (`stepDay`, bankruptcy), `market`, `marketing`,
`development`, `people` (candidates, salary bands, motivation), `monthly-close`, `queries`, `outsourcing`, `helpers`,
`rules`. The split changed no behaviour: `tests/seasons/golden-determinism.test.ts` pins the hash of the final
journal, rankings and state of a full 720-day season (AI only, and with a scripted human using every command type).

**Persistence (SQLite through `SqlClient`, WAL, `synchronous=FULL`, `foreign_keys=ON`).**
- `<data dir>/global.sqlite` (default `server-data/`, env `ENTREPRENEUR_DATA`): `server_meta` (season counter, current season), `local_accounts` (seat name plus SHA-256 of the
  secret, per season), `season_archive` (final rankings). The `users`, `sessions` and related tables of migration 0001
  are created but unused until real accounts exist (Phase 6).
- `<data dir>/seasons/<seasonId>.sqlite`: `commands` (write-ahead log of human commands with their results),
  `snapshots` (state without the ledger as JSON, `schema_version`, `ruleset_version`, checksum,
  `last_command_sequence`, `journal_entries`), the append-only `journal_entries` / `journal_lines` (UPDATE and DELETE are
  blocked by triggers), and the projections `companies`, `products`, `employees`, `segment_states`, `rankings_daily`,
  `events_log`, rebuilt in the same transaction as each snapshot. Migrations 0002 add the recovery columns.
- Write path: a command is appended (`accepted`) before it is applied; its result is stored afterwards (a refusal flips
  the row to `rejected`). A snapshot is written every game day (configurable) and on shutdown, in one transaction with
  the new journal rows and the projections; old snapshots are pruned (the 8 newest and every game month stay).
  AI commands are not logged: the AI is deterministic and re-runs during replay.
- Recovery (`recoverSeason`): newest snapshot whose checksum, JSON and journal replay are valid, then the logged commands
  with a higher sequence, stepping AI and days between them exactly like the live loop. An unusable snapshot is skipped
  for the previous one. Missing or unreadable main file: the newest recoverable of `.bak1` to `.bak3` is used, and the
  broken file is kept aside as `<file>.corrupt-<ms>`. Verified against an uninterrupted reference run.
- Backups: rotating `.bak1` to `.bak3` written with the SQLite online backup API every game month, at season end and on
  shutdown.
- First-version JSON saves (`season.json`, `registry.json`, `archive/*.json`) are imported once and renamed `*.imported`.
- Not done: catch-up of ticks missed during downtime (the clock resumes from the recovered day), Litestream, a season
  manager hosting several seasons (one running season per server), reading old seasons back from disk.

**Networking.** `networking/` is split into `game-server` (HTTP and wiring), `season-runtime` (clock, persistence,
command pipeline, season rollover), `sessions` (seat login, tokens), `ws-gateway` (protocol v1), `rate-limit` and `view`.
Protocol details and gaps: MULTIPLAYER.md, "Implementation status".

## 16. Implementation status (2026-11-22, build round 2, server track)

**Season engine additions** (same facade, same rule: no module over about 250 lines): `commands-hiring` (offers),
`hiring` (offer resolution, company appeal, view helpers), `notifications` (storage, alerts, push helpers),
`public-rules` (the limits the view exposes), `ranking` (windowed growth and margin, secondary entries with `display`).
The season state gained `hireOffers` and `notifications`; `Company.alertDays` throttles repeated alerts. Snapshots and
legacy saves written before these fields load with empty lists. Daily order in `stepDay` is now: events, market,
marketing, development, motivation, monthly close, arrears retry, bankruptcy check, investor offer expiry, health alerts,
hire offer resolution, candidate refresh, offer sweep, season-end notices.

**Networking additions:** `command-result` (the one place that shapes `command_result` and the HTTP reply), a per-connection
notification cursor in `ws-gateway`, the final push before rollover in `season-runtime`. The documented stack, layers
and dependency rules are unchanged.

**Calibration tooling:** `npm run sim -- --seeds 1-100 --policy competent [--tweak ...]` and `tools/bot-policies.ts`
(scripted players on the real command pipeline); `tests/seasons/calibration.test.ts` guards the bands. Results and the
open gaps are in ECONOMY_RULES 28.3.

