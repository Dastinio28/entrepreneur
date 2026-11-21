# ENTREPRENEUR

A stylized 3D multiplayer business simulation for Windows PC. Each player is an entrepreneur who
founds a SaaS company and competes with other players and rule-based AI companies in one shared,
server-simulated market per season.

**Status:** Phase 0 — foundation (see [docs/ROADMAP.md](docs/ROADMAP.md)).

## Stack

| Part | Technology |
|---|---|
| Client | Godot 4.7.2, typed GDScript (`client/`) |
| Server | Node.js 24 LTS + TypeScript, authoritative simulation (`server/`) |
| Database | SQLite through `node:sqlite` (global DB + one file per season) |
| Contracts | TypeScript models, zod schemas, constants and rules (`shared/`), content data (`data/`) |
| Tests | vitest + fast-check (`tests/`), headless Godot tests (`client/tests/`) |

## Repository layout

```
client/   Godot project (presentation only)
server/   authoritative server: simulation, gameplay, networking, persistence
shared/   models, schemas, constants, rules shared by server, tests and tools
data/     content and balance parameters (JSON)
tests/    server and shared tests
docs/     design and technical documentation
tools/    developer tools (Godot launcher)
```

## Prerequisites

- Node.js 24.12 or newer (runs TypeScript natively).
- Godot 4.7.2 (standard build). `tools/godot.mjs` looks for
  `%LOCALAPPDATA%\Programs\Godot\4.7.2\`; set `GODOT_BIN` to use another location.
- Git with Git LFS.

## Quick start

```powershell
npm install
npm run check
npm run client:run
```

`npm run check` runs the TypeScript type check, the server tests and the Godot headless tests.

## Documentation

- [Game design](docs/GDD.md)
- [Architecture](docs/ARCHITECTURE.md)
- [Economy rules](docs/ECONOMY_RULES.md)
- [Multiplayer](docs/MULTIPLAYER.md)
- [AI design](docs/AI_DESIGN.md)
- [Roadmap](docs/ROADMAP.md)
- [Instructions for Claude Code](docs/CLAUDE_INSTRUCTIONS.md)

No license has been granted yet: all rights reserved by default.
