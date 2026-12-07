# ENTREPRENEUR

A 3D multiplayer business simulation for Windows. Each player founds a SaaS company and competes against other players and AI-run companies in a shared market that the server simulates, one season at a time.

![Office](docs/screenshots/office.png)

## The problem

Most business games run their economy on the client, which makes them easy to cheat and impossible to compare fairly between players. ENTREPRENEUR treats the economy as a server-side system of record: every decision is a validated command, every euro is a ledger posting, and a season can be replayed from its seed to the same final ledger.

## Key features

- **Season simulation**: company and product creation, pricing, marketing, hiring and salaries, outsourced development, fundraising and loans, competitive actions, partnerships, random events, monthly close and rankings.
- **Double-entry accounting** in integer cents (`server/src/simulation/finance/ledger.ts`, `money.ts`), with ledger invariants checked by property-based tests.
- **Deterministic randomness**: a seeded PRNG with independent streams per AI company and per market (`server/src/simulation/random/prng.ts`).
- **AI competitors**: five rule-based profiles that play through exactly the same command pipeline as human players (`server/src/ai/`, `data/ai_profiles/`).
- **Seasons**: 8 seats per season, empty seats filled by AI, automatic archive and restart.
- **Social layer**: a small city with neighbourhoods, a clock, presence, filtered chat and friend lists.
- **Accounts**: email and password hashed with argon2id, hashed session tokens.
- **3D client**: animated founder in third person, home office and street, an in-game desktop computer UI and onboarding.

## Architecture

```
Godot client (presentation only)
        │  WebSocket protocol v1  (/v1/ws: push updates, idempotent commands, resync)
        ▼
Node.js server (authoritative)
  ├── networking/   gateway, rate limiting, TLS listener with PROXY protocol v1/v2
  ├── simulation/   season engine, ledger, PRNG, rules
  ├── ai/           rule-based competitor profiles
  ├── auth/         argon2id accounts and sessions
  └── persistence/  SQLite (node:sqlite): global DB + one file per season,
                    migrations, snapshots, command log, rotating backups
shared/  zod schemas, models and rules used by server, tests and tools
data/    content and balance parameters (JSON)
```

The client never decides game state. Commands are validated against shared zod schemas, applied by the simulation and persisted before the result is pushed back to every connected client. Online play runs through a TLS listener that accepts PROXY protocol headers; the server only trusts forwarded addresses from loopback.

Detailed design: [Architecture](docs/ARCHITECTURE.md) · [Economy rules](docs/ECONOMY_RULES.md) · [Multiplayer](docs/MULTIPLAYER.md) · [AI design](docs/AI_DESIGN.md) · [Game design](docs/GDD.md) · [Roadmap](docs/ROADMAP.md)

## Tech stack

| Part | Technology |
|---|---|
| Client | Godot 4.7.2, typed GDScript |
| Server | Node.js ≥ 24.12 running TypeScript natively, `ws` 8 |
| Contracts | TypeScript 7, zod 4 |
| Database | SQLite via `node:sqlite` |
| Tests | vitest 5, fast-check 4 (property-based), headless Godot test runner |
| Assets | Kenney CC0 kits, Poly Haven sky, Inter font, Tabler icons (see `client/assets/CREDITS.md`) |

## Testing

- 33 server/shared test files (`tests/**/*.test.ts`), including property-based tests on the ledger and determinism.
- 36 headless Godot test scripts (`client/tests/`), plus an end-to-end onboarding test and network smoke tests.
- The last recorded full run (2026-11-22) passed 333 server tests and 282 client tests.

```powershell
npm run check        # type check + server tests + Godot headless tests
npm run net:smoke    # multi-client network smoke test
npm run e2e:welcome  # headless end-to-end onboarding test
```

## Getting started

Prerequisites: Node.js 24.12+, Godot 4.7.2 (standard build; set `GODOT_BIN` if it is not in `%LOCALAPPDATA%\Programs\Godot\4.7.2\`), Git LFS.

```powershell
npm install
npm run check
npm run server       # start the authoritative server
npm run client:run   # start the Godot client
```

Other commands: `npm run sim` (headless season simulation), `npm run build:windows`, `npm run package:windows`.

## Status

Phases 1–5 of the [roadmap](docs/ROADMAP.md) are done: 3D prototype, economic engine, multiplayer, AI competitors and seasonal competition. Phase 6 (complete MVP) is in progress; phase 7 (load testing, security hardening, performance) is planned.

Known gaps: no password reset or email verification yet, audio not reviewed, city frame rate not yet measured.

## Future work

- Password reset and email verification.
- Load testing with many concurrent seasons.
- Balance tuning from real season data.
- Signed Windows installer.

## How it was built

Designed and directed by Dastan, with AI coding agents (Claude Code) used for implementation under written specs ([docs/CLAUDE_INSTRUCTIONS.md](docs/CLAUDE_INSTRUCTIONS.md)). Every phase has to pass its "Done when" list and the full test suite before it is merged.

## License

No license has been granted: all rights reserved.
