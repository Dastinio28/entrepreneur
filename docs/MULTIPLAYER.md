Status: Phase 0 design, protocol v1 implemented 2026-11-22 (see "Implementation status") — living document

# ENTREPRENEUR — Multiplayer Design

Related: [ARCHITECTURE.md](ARCHITECTURE.md), [GDD.md](GDD.md), [AI_DESIGN.md](AI_DESIGN.md), [ECONOMY_RULES.md](ECONOMY_RULES.md). Implemented in Phase 3; protocol version 1. Numeric limits below are initial defaults, tuned in Phase 3 and kept in the server configuration.

## 1. Model

- **Authoritative server.** The server owns the clock, the economy and all state. Clients send commands and receive views. A client can never mutate economic state.
- **Commands.** Player intent is a command (`CREATE_COMPANY`, `SET_PRODUCT_PRICE`, and so on; catalog in `shared/constants/command-types.ts`). Each command is validated and, if accepted, applied immediately between ticks in server arrival order.
- **Economic state sync.** The server sends a full `season_snapshot` on join and resync, then `tick_update` messages with changes. Clients display; they do not simulate.
- **3D world.** Client-local in the MVP. Characters of other players are not synchronized and no 3D positions are sent.
- **AI participants** use the same command pipeline on the server; they have no connection.

```mermaid
sequenceDiagram
    participant C as Godot client
    participant G as Gateway
    participant R as Season runtime
    C->>G: command {commandId, type, payload}
    G->>R: authenticated, rate-limited, schema-checked
    R->>R: authorization, business validation, log, execute
    R-->>G: result
    G-->>C: command_result {status, code, appliedAfterTick, sequence}
    R-->>G: next tick processed
    G-->>C: tick_update {tick, gameDate, changes}
```

## 2. Transport and security

- **Transport:** WebSocket (`ws`), JSON text frames only. Binary frames are rejected. Production uses `wss` through Caddy on a real domain; plain `ws` is for local development.
- **Envelope (protocol v1):** every frame is `{ "v": 1, "type": string, "seq": integer, "payload": object }`. `seq` is a per-connection, per-direction counter starting at 1; the server uses it to detect gaps and reordering. A message with an unsupported `v` gets an `error` with code `UNSUPPORTED_VERSION` and the connection is closed.
- **Size limits:** client frames up to 16 KB; server frames up to 1 MB (snapshots must stay well below it).
- **Rate limits (defaults):** 30 messages per second burst, 10 per second sustained, per connection; commands 5 per second per participant; auth endpoints 30 sign-in attempts per 10 minutes and 10 sign-ups per hour per IP address, and 5 wrong passwords in a row lock an account for 15 minutes (`TOO_MANY_ATTEMPTS`, HTTP 429 with `Retry-After`). Exceeding a limit returns `RATE_LIMITED`; repeated abuse closes the connection.
- **Heartbeats:** the client sends `ping` every 15 s; the server answers `pong` with the server time. The server closes a connection silent for 45 s.
- **Handshake and authentication:** register or log in over HTTPS, receive a session token, then send `hello` as the first WebSocket message. Messages before a valid `hello` are rejected and the connection closed after a short timeout. Details in section 3.
- **Validation:** every payload is checked with a zod schema from `shared/schemas/protocol/`. Unknown types, extra fields and malformed JSON produce `error` with code `MALFORMED_MESSAGE` and never reach the simulation.
- **Tokens:** session tokens are opaque 256-bit values, stored server-side as SHA-256 hashes, expiring, and revoked on logout. Passwords use argon2id.

## 3. Endpoints

### 3.1 HTTP

| Method and path | Purpose | Request body | Response |
|---|---|---|---|
| `POST /v1/auth/register` | Create an account and sign in | `{ email, password, displayName }` | `200 { ok, token, displayName, expiresAt, userId, participantId }` (`sessionToken` repeats `token`) |
| `POST /v1/auth/login` | Start a session | `{ email, password }` | same body as register |
| `POST /v1/auth/logout` | Revoke the current session and close its sockets | header `Authorization: Bearer <token>` | `204` (idempotent) |
| `GET /v1/auth/session` | Is this token still valid? | header `Authorization: Bearer <token>` | `200 { ok, userId, displayName, expiresAt }` or `401` |
| `GET /v1/health` | Liveness, version, sign-in options | none | `200 { ok, status: "ok", serverVersion, protocol: 1, auth: { accounts, legacyLogin } }` |
| `POST /login` | **Legacy** local login `{ name, secret }`, see 3.3 | `{ name, secret }` | `200 { ok, token, participantId }` |

Errors use `{ ok: false, code, message, error: { code, message } }` (the nested `error` repeats the pair). Login failures return the same `INVALID_CREDENTIALS` (401) whether the email or the password is wrong, and cost the same time (a throw-away argon2id verification runs for an unknown email). Passwords are never logged or returned.

### 3.3 Accounts, sessions and the legacy login

- **Registration:** the email is trimmed and lower-cased (max 254 characters); the password has 10 to 128 characters; the display name 2 to 24 letters, digits, space, `.`, `_` or `-`. A second sign-up with the same email gets `EMAIL_TAKEN` (409). The seat name shown in rankings is the display name; two accounts with the same display name get ` 2`, ` 3` suffixes.
- **Password hashing:** argon2id from `node:crypto` (`crypto.argon2Sync`), memory 19 456 KiB (19 MiB), 2 passes, parallelism 1, 32-byte tag, 16-byte random salt per password (about 30 ms per hash). The stored string is `$argon2id$v=19$m=19456,t=2,p=1$<salt>$<tag>` (base64url), so the parameters can be raised later: a login with a weaker stored hash rehashes it. Verification is constant time (`timingSafeEqual`); a tampered hash asking for absurd memory never matches.
- **Session tokens:** 32 random bytes (256 bits, base64url), returned once. Only the SHA-256 hash is stored (`sessions.token_hash`). They expire 30 days after last use (sliding: a token used more than 10 minutes after its last use is renewed for another 30 days), die on logout, and expired or long-revoked rows are purged at start-up. The token goes into the WebSocket `hello` as `sessionToken` and into `Authorization: Bearer` for the HTTP fallback.
- **Seats:** an account holds one seat per season (`account_seats`, global database). The seat is claimed on first sign-in (a full season answers `SEASON_FULL`, 403, and drops the new token), and claimed again, lazily, when the same token is used after a season rolled over, so a 30-day token survives seasons. The participant record carries `accountId` (the user id) so season history can follow the account instead of the display name.
- **Throttling:** per IP address (30 sign-in attempts per 10 minutes, 10 sign-ups per hour, in memory; behind a proxy the proxy's address is seen, so put the limit in the proxy too) and per account (5 wrong passwords in a row lock it for 15 minutes; stored, so a restart does not reset it; unknown emails are locked the same way so a lock never reveals whether an account exists). WebSocket connections keep their own token buckets (section 2).
- **Legacy local login:** `POST /login { name, secret }` (a name plus a secret kept on the player's PC) still works so `npm run server` and the game run without registering. It is controlled by `ENTREPRENEUR_LEGACY_LOGIN` (default on; `0` answers `403 LEGACY_LOGIN_DISABLED`) and advertised by `/v1/health` (`auth.legacyLogin`), which makes the client show or hide "Play offline (local)". **Turn it off on any server other people can reach.** Legacy tokens stay in memory and die with a restart or a season roll; account tokens do not.

### 3.2 WebSocket `/v1/ws`

One WebSocket per client. The first message must be `hello`.

## 4. Message catalog v1

All messages use the envelope of section 2; fields below describe `payload`.

### 4.1 Client to server

| Type | Fields | Notes |
|---|---|---|
| `hello` | `sessionToken: string`, `clientVersion: string`, `resume?: { seasonId: string, lastTick: integer }` | First message. With `resume`, the server replies with a fresh snapshot (section 8) |
| `join_season` | `seasonId: string` | Register for an open season, or attach to the season the account already participates in |
| `command` | `commandId: string (UUID)`, `type: CommandType`, `payload: object` | Payload shapes per command in `shared/schemas/protocol/` |
| `ping` | `clientTime: integer (ms)` | Heartbeat |
| `resync` | `seasonId: string` | Ask for a fresh `season_snapshot` |

### 4.2 Server to client

| Type | Fields | Notes |
|---|---|---|
| `welcome` | `userId`, `displayName`, `serverVersion`, `protocol: 1`, `serverTimeMs`, `catalog` (segments, roles, command types, limits, display names keyed by id), `seasons` (open or joined seasons summary), `participation?` (the season and seat the account is in) | Reply to a valid `hello` |
| `season_snapshot` | `season { id, name, presetId, status, startTick, endTick, startedAtMs, msPerTick }`, `tick`, `gameDate { year, month, day, hour }`, `you` (private view of own person and company), `market` (public), `competitors` (public views) | Full state at `tick` |
| `tick_update` | `tick`, `gameDate`, `you` changes, `market` changes, `competitors` changes, `rankings?` | Sent per tick, or batched when catching up; carries only changed fields |
| `command_result` | `ok`, `commandId`, `type`, `targetId?`, `message`, `error?: { code, message }`, plus `status: "accepted" \| "rejected" \| "duplicate"`, `code`, `appliedAfterTick`, `sequence` | One per `command`; `code` is `OK` when accepted; `targetId` is the id of the product, employee, hire offer, offer or loan the command created or affected; `message` is human wording (the refusal reason when `ok` is false) |
| `notification` | `id`, `day`, `kind`, `severity: "info" \| "warning" \| "critical"`, `title`, `body` | Pushed once per notification (hire answers, payroll, runway, insolvency, investor offers, events, season end); the same objects are listed in the view as `notifications` |
| `season_status` | `seasonId`, `status` (`scheduled`, `open`, `running`, `ended`, `archived`), `reason?`, `participantCount`, `startsAtMs?` | Lifecycle changes |
| `error` | `code`, `message`, `refSeq?` | Protocol-level errors |
| `pong` | `clientTime`, `serverTimeMs` | Heartbeat answer |

### 4.3 Private and public views

- **`you` (private):** own person (personal cash, shares), own company in full (cash, ledger-derived statements, products with customers and MRR, employees with salaries, loans, open offers, cap table, candidates, marketing budgets, notifications).
- **`market` (public):** segments (potential customers, demand modifier, reference price), live products' public data, public events, season clock.
- **`competitors` (public):** per competitor: participant id, display name, kind (`human` or `ai`), company name, status, live products (name, public price, quality index, segments), market share, rank, public valuation estimate. Never cash, salaries, budgets, private offers or cap-table details.

## 5. Command processing

1. **Receive and rate-limit.** The connection must be authenticated and attached to a season in `running` status. The MVP accepts commands only while the season is `running`.
2. **Schema validation** (zod). Failure: `rejected` with `INVALID_PAYLOAD`.
3. **Idempotency check.** A `commandId` already seen for this participant returns `duplicate` with the original `code`, `appliedAfterTick` and `sequence`, and applies nothing.
4. **Authorization.** The actor must own the target (company, product, employee, offer). Failure: `NOT_OWNER`.
5. **Business validation** on the current state. Failure: `rejected` with a specific code.
6. **Log, then apply.** An accepted command is appended to the command log (write-ahead) with its sequence number, then applied; journal entries and domain events are produced.
7. **Result.** `command_result` is sent with `appliedAfterTick` (the last completed tick when applied) and the season-wide `sequence`. Economic consequences appear from the next tick.

Commands are applied immediately between ticks, in server arrival order, never during a tick. Replaying the logged commands at the same positions reproduces the season exactly.

### 5.1 Error codes

| Code | Meaning |
|---|---|
| `OK` | Accepted |
| `INVALID_PAYLOAD` | Schema validation failed |
| `UNKNOWN_COMMAND` | Command type not in the catalog |
| `NOT_AUTHENTICATED` | No valid session |
| `NOT_IN_SEASON` | Account is not a participant of the season |
| `SEASON_NOT_RUNNING` | Season is not in `running` status |
| `NOT_OWNER` | Actor does not own the target |
| `NOT_FOUND` | Referenced entity does not exist |
| `COMPANY_ALREADY_EXISTS` | Participant already has a company |
| `NO_COMPANY` | Command needs a company and none exists |
| `COMPANY_NOT_ACTIVE` | Company is insolvent or bankrupt |
| `INSUFFICIENT_PERSONAL_CASH` | Contribution exceeds personal cash |
| `INSUFFICIENT_COMPANY_CASH` | Payment would make company cash negative |
| `INVALID_AMOUNT` | Amount outside the allowed range |
| `INVALID_NAME` | Name empty, too long or not allowed |
| `NAME_TAKEN` | Company or product name already used |
| `INVALID_SEGMENT` | Unknown or not allowed segment |
| `PRODUCT_WRONG_STATUS` | Action not allowed in the product's current status |
| `PRICE_OUT_OF_RANGE` | Price outside the allowed bounds |
| `CANDIDATE_UNAVAILABLE` | Candidate was hired by another company or expired |
| `OFFER_TOO_LOW` | Salary offer below the candidate's minimum |
| `EMPLOYEE_NOT_FOUND` | Employee does not exist in the company |
| `FINANCING_NOT_ELIGIBLE` | Criteria for the requested financing not met |
| `OFFER_NOT_OPEN` | Offer expired, accepted or declined |
| `RATE_LIMITED` | Too many messages or commands |
| `MALFORMED_MESSAGE` | Frame is not valid JSON or fails the envelope schema |
| `UNSUPPORTED_VERSION` | Protocol version not supported |
| `MESSAGE_TOO_LARGE` | Frame exceeds the size limit |
| `SESSION_REPLACED` | A newer connection for the account took over (section 7) |
| `SERVER_RESTARTING` | Planned restart; reconnect with backoff (section 10) |
| `INTERNAL_ERROR` | Unexpected server failure; the command had no effect |

Codes are stable identifiers: add new ones at the end of the catalog, never rename or reuse. The final authoritative list lives in `shared/constants/` and the client maps each code to a plain-English message.

## 6. Visibility rules

- **Own company: in full.** Everything the player needs to run it.
- **Competitors: public information only.** Name, kind, public price, quality index, segments served, market share, rank, public valuation estimate, public events. **Never cash, salaries, budgets, cap table or private offers.**
- AI companies are labelled as AI in the participant list.
- Rankings are computed by the server from server-validated data and published daily; the client cannot influence them.
- The view builder is a single server component; clients and AI agents use the same builder with the same output, and tests assert that no private field of another participant appears in any outgoing message.

## 7. Reconnection and offline behaviour

- **The world continues** while a player is offline. The scheduler does not depend on connections.
- **Current settings keep running:** prices, marketing budgets, salaries, development budgets and open obligations continue as configured. An optional marketing auto-pause threshold may be added later (GDD Q2).
- **Reconnection:** the client reconnects with exponential backoff starting at 1 s and doubling to a maximum of 30 s, with jitter, and keeps retrying while the player is in a season. A token that has expired or been revoked requires logging in again.
- **Resume:** `hello` with `resume { seasonId, lastTick }` returns `welcome` then a fresh `season_snapshot`. No incremental replay is attempted in v1; a snapshot is always cheaper to get right. Missed notifications are included as a list in the snapshot's `you` view.
- **Newest connection wins:** when an account connects while another connection for it is active, the older connection receives `error` with code `SESSION_REPLACED` and is closed. One account has at most one active connection.
- **In-flight commands:** after reconnecting, a command whose result was not received may be resent with the same `commandId`; idempotency returns `duplicate` with the original result.

## 8. Season lifecycle and matchmaking

```mermaid
stateDiagram-v2
    [*] --> scheduled
    scheduled --> open: registration opens
    open --> running: start time reached, composition locked, AI fill
    running --> ended: end tick reached
    ended --> archived: results saved, stats updated
    archived --> [*]
```

- **Registration while open:** `join_season` registers an account for a seat (maximum 8 participants). Humans may leave before the start; the seat is freed.
- **Lock at start:** at start the composition is fixed. Remaining seats are filled with AI (profiles by seeded shuffle, at least 3 distinct profiles when 3 or more AI).
- **No late join in the MVP.** `join_season` on a running season returns `SEASON_NOT_OPEN`.
- **End:** at `endTick` the runtime stops ticking, computes the final ranking and sends `season_status: ended` and a final snapshot with the ranking.
- **Archive:** results are written to the global database, player stats and rewards updated, the season database is closed and kept read-only. `season_status: archived` follows.
- **Next season:** a new season is created and enters `open`. Players are notified and may register.
- **Season-level error codes:** `SEASON_NOT_OPEN`, `SEASON_FULL`, `ALREADY_REGISTERED`, `SEASON_NOT_FOUND` (added to the catalog in section 5.1 at implementation time).

## 9. Time synchronization

- The server tick and the wall clock define the game time: `targetTick = floor((now − startedAt) / msPerTick)`. Every `season_snapshot` carries `startedAtMs`, `msPerTick`, `tick` and `serverTimeMs` (in `welcome` and `pong`).
- The client estimates the offset between its clock and the server's from `pong` round-trip times and displays an **interpolated game clock** between ticks: `displayedGameTime = tick + (estimatedServerNow − tickStartMs) / msPerTick`, never ahead of the next tick the server has not yet confirmed.
- The clock is display only. A client cannot pause, accelerate or rewind the season, and nothing it sends can alter tick pace.
- Presets (`shared/rules/season_presets.json`): `standard` (24 game months over 30 real days, 150 s per tick), `blitz` (24 hours, 5 s per tick), `test` (no wall clock).

## 10. Server restart and recovery as players see it

- On a planned restart, the server writes a snapshot per running season, then sends `error` code `SERVER_RESTARTING` and closes sockets with a clear close code.
- On a crash or restart the clients' backoff loop reconnects automatically; the login screen is not shown unless the token has expired.
- After restart the server recovers each season (latest snapshot plus replay of logged commands), catches up ticks missed during downtime in bounded batches, and then accepts connections. Players see the game clock jump forward to the real target tick and receive a fresh snapshot.
- No accepted command is lost: a command the player saw as accepted is in the write-ahead log. A command with no result before the crash may be resent and is resolved by idempotency.
- Players are shown a notification: "The server restarted. Your company kept running."

## 11. Godot JSON pitfalls

Godot's `JSON.parse` returns every number as `float`. Rules for the client:

- Money, ticks, counts, basis points and milli-units are integers on the wire but arrive as floats: **cast with `int()`** at the decoding boundary before formatting or comparing. A helper in `scripts/net/` performs the cast for known fields.
- Money is integer cents and always a safe integer (below 2^53), so the float representation is exact; the cast must still be applied.
- **Ids are strings** (`company_3`, `product_2`, `employee_17`, command UUIDs); never numeric.
- Send integers as JSON numbers without decimals; `JSON.stringify` of a float with a zero fraction may print `1000.0`, which the server's schemas reject for integer fields. The client casts to `int` before serializing commands.
- Large values are never serialized in exponent form for integer fields; schemas require safe integers.

## 12. Test plan

| Area | Tests |
|---|---|
| Multi-client | Several simulated clients join one season; each receives correct private views and only public data about others; rankings identical for all |
| Visibility | For every message type, assert no competitor cash, salary, budget or private offer appears |
| Duplicate commands | Same `commandId` sent twice returns `duplicate` with the original result and no second effect; resend after reconnect |
| Ordering | Commands from two clients applied in arrival order with increasing `sequence`; replay of the log reproduces final state |
| Malformed input | Invalid JSON, wrong envelope, unknown types, wrong payload types, oversized frames, binary frames, version mismatch: `error` or `rejected`, never a crash or state change |
| Authentication | Register, login, logout, expired and revoked tokens, `hello` required first, wrong password, replaced session |
| Rate limits | Burst and sustained limits per connection and per participant; auth endpoint throttling; connection closure on repeated abuse |
| Disconnect and reconnect | Backoff behaviour; resume returns a fresh snapshot; world continues; settings keep running while offline; newest connection wins |
| Restart recovery | Kill the server mid-season; restart; state equals an uninterrupted reference run; no accepted command lost; clients reconnect automatically |
| Lifecycle | Registration while open, AI fill on start, no late join, end, archive, next season created |
| Time sync | Offset estimation with simulated latency; interpolated clock never runs ahead of confirmed ticks |
| Godot client | Decoding of every message fixture, `int()` casts of money and ticks, string ids, serialization of commands without decimals |

## Implementation status (2026-11-22, build round 3, auth track)

**Accounts are implemented** (`server/src/auth/`, migration `0003_accounts.sql`): register, login, logout, session
check, argon2id, hashed 256-bit tokens with 30-day sliding expiry, per-IP and per-account throttling, per-season seats
(section 3.3). The WebSocket `hello` takes an account token exactly like a legacy one; logging out closes the sockets
of that token (close 4401). The old name + secret login stays behind `ENTREPRENEUR_LEGACY_LOGIN`.
Client: `ApiClient.register()`, `login_with_password()`, `logout()`, `login_offline()`, signal
`auth_changed(signed_in, display_name, error)`; the token lives in `user://session.cfg` (`SessionStore`, bound to the
server address, never the password) and is resumed at start-up; a reconnect reuses the token (an account session does not
sign in again), and close 4401 (expired, revoked, or no seat) returns to the sign-in screen. The sign-in card
(`docs/screenshots/login.png`) has "Sign in" and "Create account" tabs and, when the server allows it, "Play offline (local)".
Tests: `tests/auth/` (passwords, lockout, expiry, hello with/without token, flag, restart, season roll),
`client/tests/unit/test_net_accounts.gd`, `test_ui_login.gd`, and `npm run net:smoke` (register, restart, sign out, sign in).
**Not done:** email verification and password reset (no mail server), changing the password or display name, a
"sign out" entry in the in-game menu (the client track wires `ApiClient.logout()`), and season history keyed by account
in `view.ts` (the `accountId` field is set; the economy track reads it).

## Implementation status (2026-11-22, build round 1)

Server: `server/src/networking/` (`npm run server`, port 7420, 127.0.0.1 only). Codecs and limits:
`shared/schemas/protocol/messages.ts`. Client: `client/scripts/net/api_client.gd` (WebSocketPeer) and
`net_protocol.gd` (frame codec, backoff, integer rule).

**Implemented (protocol v1, `/v1/ws`):**
- Envelope `{v, type, seq, payload}` with a per-direction `seq`; a client `seq` that does not increase is refused.
  Text frames only: a binary frame gets `MALFORMED_MESSAGE` and close 1003. Client frames over 16 KB get
  `MESSAGE_TOO_LARGE` (close 1009); server frames are capped at 1 MB. A wrong `v` gets `UNSUPPORTED_VERSION` and closes.
- Client messages: `hello`, `join_season`, `command`, `ping`, `resync`. Server messages: `welcome`, `season_snapshot`,
  `tick_update`, `command_result`, `season_status`, `error`, `pong`. Payloads are validated with zod; unknown types,
  extra fields and malformed JSON never reach the simulation.
- `hello` must come first (10 s timeout, close 4401). Sign-in is still the local seat login
  `POST /login {name, secret}`; its token goes into `hello`. Tokens live in memory, so after a server restart the
  client signs in again before reconnecting. Email accounts (argon2id, `/v1/auth/*`) arrived in round 3, see the status section at the top.
- `welcome` is followed by a full `season_snapshot`. After every simulated day each connected seat gets a
  `tick_update`, and the sender of a command gets one right after it. **Deviation from section 4:** snapshot and
  update carry the whole participant view (`view`, the object `buildView` has always produced) plus `tick`,
  `gameDate` and `serverTimeMs`, not separate `you`, `market` and `competitors` fields and not deltas; a view is
  about 10-20 KB. `welcome.catalog` carries segments, command types and limits only.
- Commands: `command_result {commandId, status: accepted|rejected|duplicate, ok, code, message, id?, appliedAfterTick,
  sequence}`. Every command is written to the `commands` table before it is applied. A repeated
  (participant, commandId) returns `duplicate` with the stored result and applies nothing. Rejections use the engine
  codes (for example `INSUFFICIENT_FUNDS`), which differ from the catalog in section 5.1; aligning them is open.
- Limits: 30-message burst and 10 per second per connection (`RATE_LIMITED`, close 1008 after 20 violations);
  5 commands per second per participant. Heartbeat: the client pings every 15 s and the server closes a connection
  silent for 45 s. Newest connection wins (`SESSION_REPLACED`, close 4409). A planned stop sends `SERVER_RESTARTING`
  and closes with 1012. When a season ends every client gets `season_status {status: archived, nextSeasonId}` and is
  closed with 4410; tokens are void in the new season, so the client signs in again.
- Client reconnection: backoff 1 s doubling to 30 s with 25 % jitter; commands without a result are resent with the
  same id after reconnecting; close 4409 stops the retry loop (the seat is open elsewhere).
- Deprecated fallback kept: `GET /state` and `POST /command` (header `Deprecation: true`), `GET /health`, `GET /v1/health`.
- The clock runs on the server only (`ENTREPRENEUR_MS_PER_DAY`, default 5000 ms per game day). Persistence and recovery
  (SQLite, a snapshot every game day, replay of the command log) are described in ARCHITECTURE.md section 7.

**Not implemented yet:** `resume` (a fresh snapshot is always sent), the season lifecycle before
`running` (`scheduled`, `open`), time-sync interpolation in the client, and
catch-up of ticks missed during downtime (the clock resumes from the recovered day).

**Tests:** `tests/multiplayer/websocket.test.ts` (3 clients, visibility, malformed and oversized frames, duplicate ids,
rate limits, resume and replacement, restart and season end), `game-server.test.ts`, `security.test.ts`, `load.test.ts`
(HTTP fallback), `tests/persistence/`, `client/tests/unit/test_net_protocol.gd`, and the end-to-end
`node tools/net-smoke.mjs` (real server, real Godot client; the server process is killed and restarted).


## Security checks (night of 22/11)

- Bodies over 16 KiB are refused up front with HTTP 413 (`PAYLOAD_TOO_LARGE`) and the connection is closed.
- Five wrong secrets in a row lock a name for one minute (HTTP 429, `TOO_MANY_ATTEMPTS`); a correct login resets the counter.
- `tests/multiplayer/security.test.ts` covers the lock, oversized and hostile payloads (prototype keys, negative, huge, non-integer, string and object amounts, path-like ids, arrays, null) and spoofed participant ids: the identity always comes from the bearer token.

## Implementation status (2026-11-22, build round 2, server track)

**Command results.** Every `command_result` (WebSocket) and every `POST /command` reply (HTTP fallback) carries
`{ ok, commandId, type, targetId?, message, error?: {code, message} }` and still carries the older fields (`status`,
`code`, `id` equal to `targetId`, `sequence`, `appliedAfterTick`). `type` is the command type, `targetId` the id the
command created or affected (company, product, `hoffer_*` hire offer, investor offer, loan), `message` human wording
(a successful command has one too; the handler's own wording wins, for example the answer time of a hire offer).
A refusal has `ok: false`, `code`, `message` and the same pair under `error`. A rate-limited command answers the same
way (`RATE_LIMITED`). A duplicate `commandId` returns the stored result, message and `targetId` included.
`ApiClient.command_finished(result)` passes the whole object through; offline refusals are built in the same shape.

**New commands.** `MAKE_HIRE_OFFER {candidateId, salaryCents}`, `WITHDRAW_HIRE_OFFER {offerId}`. `HIRE_CANDIDATE
{candidateId}` still works but is **deprecated**: it makes a hire offer at the candidate's asking salary (clamped to
the allowed range); it no longer hires instantly. Rules: ECONOMY_RULES 16.9. Error codes added: `OFFER_PENDING`,
`TOO_MANY_OFFERS`, `CANDIDATE_LEAVING`, `OFFER_CLOSED`, `SALARY_RANGE`, `UNKNOWN_OFFER`.

**View additions** (existing fields untouched; each one is absent-safe for the client):
- `rules { maxProductsPerCompany, minPriceCents, maxPriceCents, maxDailyMarketingCents, maxOutsourcedMonthlyCents,
  salaryRanges {developer|sales_manager|marketing_specialist: {minCents, maxCents}}, bankruptcy {insolvencyGraceDays
  (60), insolvencyWarningDays (30)}, hiring {offerResolutionDays (3), maxEmployees, maxPendingOffers,
  reservationBp}, financing {offerValidityDays} }`: read from the same constants the command handlers enforce.
- `candidates[i].competingOffers`: number of pending offers on that candidate from other companies (never their salaries).
- `company.hireOffers [{id, candidateId, candidateName, role, salaryCents, status: pending|accepted|rejected|withdrawn|expired,
  createdDay, resolvesDay}]`: pending first, then the latest resolved ones (kept 30 days).
- `notifications [{id, day, kind, severity, title, body}]`: the latest 30 of this participant, newest first. Kinds:
  `hire_accepted`, `hire_rejected`, `hire_expired`, `payroll_missed`, `loan_missed`, `low_runway`, `insolvency_warning`,
  `bankruptcy`, `investor_offer`, `investor_offer_expired`, `event`, `season_ending` (30 and 7 days before the end),
  `season_ended`. Only human participants receive notifications.
- `rankings.secondary.<key>[]` entries are `{rank, companyName, value, display, unit, isMe}`; `value` is `null` and
  `display` is `"n/a"` while the company is below the data threshold (ECONOMY_RULES 23.5). `unit` is `%/yr`, `%` or `pts`.
  Company `kpis.growthBp` and `kpis.operatingMarginBp` are `null` in the same situation.
- `seasonResult { finalRankings (same shape as rankings.overall), myRank, competitors, endedDay }` while `status` is `ended`.
- `seasonHistory [{seasonId, name, endedDay, rank, competitors, scorePoints, mrrCents, valuationCents, companyName}]`:
  this player's finished seasons, newest first, matched by the name they played under (empty array if none).

**Notification push.** Message `notification` with the same object as the view entries. The gateway keeps, per
connection, the highest notification sequence already sent: a snapshot (join, reconnect, `resync`) includes the list and
pushes nothing for it; every `tick_update` is preceded by a `notification` frame for each new one. `ApiClient` adds the
signal `notification_received(notification: Dictionary)`: it records the ids of a snapshot silently, announces a new id
exactly once whether it arrives as a push or only inside a later view (dedupe by id), and forgets the ids on each new
snapshot because ids restart with every season.

**Season end.** When the last day is simulated the final results are archived (global database) first, then the last
`tick_update` is pushed (it already carries `seasonResult` and the new `seasonHistory` entry), then every client is
closed with 4410 and the next season starts. A client that wants to keep the end screen must keep the last ended view:
`ApiClient.state` is replaced by the new season's snapshot after the reconnect.

**Tests:** `tests/multiplayer/contracts.test.ts` (result contract over WebSocket and HTTP, duplicates, rate limit,
notification push and dedupe, snapshot after being offline, season result and history across a restart),
`tests/simulation/hiring-offers.test.ts`, `notifications-rankings.test.ts`, `payroll-arrears.test.ts`,
`tests/persistence/offers-notifications-persistence.test.ts`, `client/tests/unit/test_net_api_client.gd`.


## 13. World protocol (round 4, server track)

All frames keep the `{v, type, seq, payload}` envelope. New client messages:

| type | payload |
|---|---|
| `presence` | `{x, z, yaw, anim: idle\|walk\|run\|sit\|sleep, at?: ''\|desk\|bed}` (max 15/s, speed-checked) |
| `travel` | `{standId}` (taxi; must stand near a stand) |
| `chat` | `{text (max 200), to?: participantId}` (3 burst, 1/s; local within 20 m, `to` = private, friends/acquaintances only) |
| `emote` | `{id: wave\|thumbs_up\|laugh\|clap\|shrug\|angry}` (1/s) |
| `block` / `mute` | `{participantId, on}` |

New server messages: `presence_update` `{serverTimeMs, clock, full, players[{id, name, kind, homeSlot, company?, x, z, yaw, anim, district, activity, online}]}` (every 100 ms; AI founders included as NPCs), `presence_correction` `{x, z, reason}`, `chat_message` `{id, from, fromName, text, sentAtMs, scope: local\|private, to?}`, `emote` `{from, id}`. New error codes: `CHAT_NOT_ALLOWED`, `BLOCKED`.

Social and economic actions use the existing `command` message (see ECONOMY_RULES 33): `SOCIAL_INTERACT`, `SEND_FRIEND_REQUEST`, `RESPOND_FRIEND_REQUEST`, `DECLARE_RIVALRY`, `MAKE_PEACE`, `RESPOND_PEACE`, `PROPOSE_PARTNERSHIP`, `RESPOND_PARTNERSHIP`, `END_PARTNERSHIP`, `OFFER_FOUNDER_LOAN`, `RESPOND_FOUNDER_LOAN`, `POACH_EMPLOYEE`, `RETENTION_BONUS`, `SMEAR_CAMPAIGN`, `PR_RESPONSE`, `DECLARE_PRICE_WAR`, `MEET_CLIENTS`. Block and mute lists are persisted (`social_lists`, global migration 4).

## 14. Hourly updates and clock

Every game hour the server sends a light `tick_update` `{tick, gameDate, serverTimeMs, clock, light: true, founder, social}` without `view`; the last hour of a day sends the full one with `view`. `clock` is `{msPerDay, msPerTick, day, hour, minute, isNight, startedAtMs}`; the client interpolates `gameHours = (serverNow - startedAtMs) / msPerTick` to drive day and night. `season_snapshot.season` also carries `startedAtMs` and `msPerTick`. The `view` gains `founder` (energy, physical, mental, activity, placeId, productivityBp, isNight, ...), `social` (reputation, relations, partnerships, founderLoans, hostile, blocked, muted, feed) and `world` (places and gated commands). Human seats run location-gated commands only at their place when `worldGates` is on (`ENTREPRENEUR_WORLD_GATES`, default on for `npm run server`).

## 15. Playing with friends from the Windows zip (round 5)
The player only runs `ENTREPRENEUR.exe`. On the welcome page:
- **On this PC**: the game starts its bundled server on 127.0.0.1:7420 (LocalServer autoload; reuses a server already answering on that port).
- **Host for friends**: same server bound to 0.0.0.0; the page shows `<LAN IPv4>:7420`. Windows asks once to allow `node.exe` through the firewall (private networks).
- **Join a friend**: the client connects to the typed address; no local server.
Over the internet the host must forward TCP 7420 on the router (or a hosted server is used): not automated.

## 16. Public online city (Tailscale Funnel, free and permanent)
- **Address:** `https://entrepreneur.tail9cb88b.ts.net` (port 443), shipped in `client/data/online.json`; the welcome page shows **Play online** first when this file has an address.
- **Host PC:** `npm run build:windows && npm run package:windows && npm run host:install` copies the server to `%USERPROFILE%\EntrepreneurHost`, writes `host-supervisor.mjs` and registers the scheduled task **ENTREPRENEUR Online Server** (at logon, hidden through `conhost --headless`, restarts the server if it stops). The server listens on 127.0.0.1:7420 only; saves are the game's own (`%APPDATA%\Godot\app_userdata\ENTREPRENEUR\server-data`), so "On this PC" on the host is the same city.
- **Internet access:** Tailscale (free personal plan, Windows service) with `tailscale funnel --bg --https=443 http://127.0.0.1:7420`. Tailscale terminates HTTPS with a public certificate; the client verifies it against the system authorities (`OnlineConfig.tls_for`). WebSocket goes over `wss://`.
- **Security:** accounts only (`ENTREPRENEUR_LEGACY_LOGIN=0`), argon2id passwords, per-address rate limits on the real player address (`ENTREPRENEUR_TRUST_PROXY=1` reads X-Forwarded-For from loopback only), 16 KiB bodies, lockouts, 8 human seats.
- **Limit:** the city is online while the host PC is on and its Windows session is open.
- **Check:** `node tools/godot.mjs --headless --path client --script res://tests/online_smoke.gd` (HTTPS health, refused sign-in, wss open; creates no account).
- An encrypted tunnel port with PROXY protocol (`ENTREPRENEUR_TLS_PORT`, `tls-listener.ts`) remains available for TCP tunnels; playit.gg's free plan only carries Minecraft over TCP, so it is not used.
