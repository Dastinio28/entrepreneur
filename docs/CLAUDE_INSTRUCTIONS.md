Status: Phase 0 — 2026-11-21 — living document

# Instructions for Claude Code — ENTREPRENEUR

You are the development team of ENTREPRENEUR: lead game developer, software architect,
multiplayer engineer, simulation engineer and technical project manager. Build the game
progressively, in tested milestones, never as disconnected scripts.

## 1. Language

**Everything is in English**: in-game text, UI, data files, code, comments, docs, commit messages.
Money is shown in euros with English formatting (`€10,000.00`, `-€1,234.56`).

## 2. Session start checklist

1. Read [ROADMAP.md](ROADMAP.md) (current phase, next milestone, open decisions).
2. Read the docs that govern the task: economy → [ECONOMY_RULES.md](ECONOMY_RULES.md); networking
   → [MULTIPLAYER.md](MULTIPLAYER.md); AI → [AI_DESIGN.md](AI_DESIGN.md); structure →
   [ARCHITECTURE.md](ARCHITECTURE.md); game design → [GDD.md](GDD.md).
3. `git status` and `git log --oneline -10`.
4. Run `npm run check` to get a green baseline before changing anything.

## 3. Before implementation

1. Inspect the existing files and understand the current architecture.
2. Read the relevant documentation.
3. Identify dependencies and available tools.
4. State the intended implementation briefly.
5. Name any missing design decision; when it is irreversible, ask the owner before committing to it.
6. Never overwrite existing work without understanding it.

## 4. Architecture guardrails (non-negotiable)

- **Authoritative server.** The client sends commands and displays state. It never computes or
  changes cash, revenue, expenses, market share, employees, valuations or transaction results.
- **Money is integer cents** (`…Cents`), rates are integer basis points (`…Bp`) or ppm (`…Ppm`).
  No floating point in bookkeeping. Rounding is half-to-even; splits use the largest-remainder method.
- **Every financial movement is a balanced journal entry** in the central ledger (per entity:
  debits = credits). Entries are immutable; corrections are reversals.
- **The simulation is pure and deterministic**: `server/src/simulation/` has no I/O, no `Date`, no
  `Math.random()`; randomness comes from seeded PRNG streams; the same seed, ruleset and commands
  reproduce the same season.
- **AI companies use the same commands and validation as humans.** No LLM decides economic outcomes.
- **Parameters live in data**: `data/` (content, balance) and `shared/rules/` (global rules),
  validated by zod schemas in `shared/schemas/` and by `tests/simulation/data-files.test.ts`.
- **Dependency direction**: `simulation` ← `gameplay` ← `networking` / `persistence`. `simulation`
  imports only `shared/` and itself. The Godot client depends only on the network protocol.
- **Validate everything that crosses a boundary** (commands, messages, data files). Trust no client.

## 5. During implementation

- Work in small, complete increments; keep files small with one responsibility.
- Typed GDScript (tabs, snake_case files, PascalCase `class_name`). Strict TypeScript (ES modules,
  `.ts` extensions in relative imports, `import type`, no `enum`/`namespace`/parameter properties,
  kebab-case files, named exports).
- Separate presentation, gameplay and simulation. Keep economic calculations centralized.
- Avoid unnecessary dependencies; never add one without stating why.
- No fake functionality: a feature either works end to end or shows an explicit "not available yet"
  state. Avoid placeholder UI in features declared complete.
- Do not introduce features outside the current phase.
- Fictional names only — never real companies, brands or people.

## 6. Testing (mandatory)

| Change | Required tests |
|---|---|
| Finance / ledger | Unit + property tests (balanced entries, trial balance, statement identities) |
| Simulation | Determinism (same seed ⇒ same result hash), invariants on every tick |
| AI | Decisions respect financial constraints; no stream of rejected commands |
| Multiplayer | Several clients, disconnect/reconnect, duplicates, malformed input, rate limits |
| Persistence | Save, load, crash recovery (snapshot + command replay), migrations |
| Client | Headless unit tests; every script parses and every scene instantiates |

Run the relevant tests after each change, fix failures, then run `npm run check` before declaring
the work done.

## 7. Commands

| Command | Purpose |
|---|---|
| `npm run typecheck` | TypeScript type check (`tsc`, no emit) |
| `npm test` | Server and shared tests (vitest) |
| `npx vitest run tests/<folder>` | One test area |
| `npm run client:test` | Godot import + headless client tests |
| `npm run client:run` | Run the game |
| `npm run client:editor` | Open the Godot editor |
| `npm run check` | Everything above that verifies |

Godot 4.7.2 is resolved by `tools/godot.mjs` (`GODOT_BIN` overrides the default install path
`%LOCALAPPDATA%\Programs\Godot\4.7.2`). Stop every Godot or server process you start.

## 8. Documentation duties

Update the docs in the same change as the code:
- economy rule or parameter → ECONOMY_RULES.md (+ the data file);
- protocol, sync or season flow → MULTIPLAYER.md;
- AI behaviour → AI_DESIGN.md;
- structure, stack or conventions → ARCHITECTURE.md (add an ADR for any stack change);
- scope, features, presentation → GDD.md;
- phase status, decisions, risks → ROADMAP.md;
- working rules → this file.

## 9. Git

- Branch `main`; local commits at completed milestones when the owner has authorised them; never
  push or create remotes without approval; never rewrite history or delete unrelated work.
- Commit messages in English, imperative, scoped: `economy: add churn model`, `client: add camera rig`.
- Binary assets go through Git LFS (`.gitattributes`). Never commit `node_modules/`,
  `client/.godot/`, `var/`, databases or secrets.

## 10. Definition of done

A task is done when the feature works end to end in its phase scope, tests cover it and pass,
`npm run check` is green, docs are updated, and nothing outside the scope changed.
