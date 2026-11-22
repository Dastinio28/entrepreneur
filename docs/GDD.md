Status: Phase 0 — 2026-11-21 — living document

# ENTREPRENEUR — Game Design Document

Related documents: [ECONOMY_RULES.md](ECONOMY_RULES.md) (formulas and parameter values), [AI_DESIGN.md](AI_DESIGN.md), [MULTIPLAYER.md](MULTIPLAYER.md), [ARCHITECTURE.md](ARCHITECTURE.md), [ROADMAP.md](ROADMAP.md).

All game text, data and documentation are in English. Money is shown in euros with English formatting: `€10,000.00`, negative `-€1,234.56`. No localization in the MVP; UI strings are kept in one place so localization stays possible later.

## 1. Vision and pillars

ENTREPRENEUR is a stylized 3D multiplayer business simulation for Windows PC. The player is a founder who walks around a home office and a street block, sits at a desk computer, and runs a software company in competition with other founders, human and AI, inside a shared market. The aim is to teach entrepreneurship through decisions, competition and consequences, and to feel like running a business rather than filling in a spreadsheet.

Design pillars:

1. **Decisions with consequences.** Every economic outcome traces back to a decision, a competitor's move or an event. Nothing is random without a visible cause.
2. **A living shared market.** Segments are shared. Your price, quality and marketing change what competitors earn, and theirs change what you earn. Market share is computed by the simulation, never set by a script.
3. **Honest finance.** Cash, revenue, profit, debt, equity and valuation are different things. A profitable company can run out of cash. Valuation is not cash. A central double-entry ledger backs every number on screen.
4. **Fair and authoritative.** The server owns the economy. There is no pause, no acceleration, no client-side advantage. AI competitors obey the same rules as humans.
5. **Readable at a glance.** Dashboards answer "how am I doing and what should I do next" in seconds. Any key decision is within two clicks of the desk computer home screen.
6. **Season-based replay.** Each season is a fresh start in a fixed environment; reputation, history and cosmetics persist.

## 2. Target player and platform

- **Player:** adults and students interested in business and strategy games, comfortable with dashboards, looking for competitive but not twitch-based play. Sessions are short (5–20 minutes) and spread over days, because the world continues in real time.
- **Platform:** Windows 10/11 PC, Godot 4.7.2 client (Forward+). Reference minimum-spec machine: Ryzen 7 7730U with Radeon Vega integrated GPU, 16 GB RAM. Target: 60 FPS at 1080p, medium settings, on that machine.
- **Input:** keyboard and mouse. Mobile and consoles are out of scope.
- **Connectivity:** online only. A server hosts seasons; the client needs a connection to play. Offline single-player is not planned.

## 3. Core loops

### 3.1 Session loop (minutes)

```mermaid
flowchart LR
    A[Log in, resume] --> B[Read notifications and news]
    B --> C[Review dashboards at the desk computer]
    C --> D[Decide: product, price, marketing, team, financing]
    D --> E[Commands validated and applied by the server]
    E --> F[Watch the next ticks change the numbers]
    F --> G[Walk around, customize, or log out]
    G -->|world keeps running| A
```

The player acts between ticks. Commands apply immediately and their economic consequences appear in the next tick (see [MULTIPLAYER.md](MULTIPLAYER.md)). Logging out never pauses the company: current settings keep running.

### 3.2 Season loop (weeks)

```mermaid
flowchart LR
    S1[Scheduled] --> S2[Open: registration]
    S2 --> S3[Running: composition locked, AI fill]
    S3 --> S4[Ended: final ranking]
    S4 --> S5[Archived: results, stats, rewards]
    S5 --> S1
```

Inside a running season the arc is: found the company, build and launch a first product, find a segment, grow customers, hire, survive cash crunches, raise or borrow money if useful, defend against competitors, and finish with the strongest company on the overall score (section 10).

## 4. Setting and presentation

### 4.1 World

- **Home office.** A small modern room: desk, chair, computer, shelves, window, lights. It is the player's headquarters in the MVP (`office: home_office`). The computer is the only management interface.
- **Street block.** One basic street block outside the home, for walking and atmosphere. In the MVP it has no economic function.
- **Third-person character.** Persistent stylized humanoid with idle, walk, run, sit and interact animations; WASD movement, mouse-orbit camera with collision and zoom, sprint, smooth acceleration.
- **3D world is client-local in the MVP.** Other players' characters are not synchronized (open question Q4).

### 4.2 Desk computer OS

Pressing the interaction key at the computer moves the camera to the screen and opens an in-game operating system: window manager, app launcher, notification area. Apps (planned): Company, Product, Market, Team, Finance, Investors, News, Rankings. Until connected to a server, each app shows an explicit "Not connected yet" state; the client never shows fake data.

### 4.3 Visual identity

- **3D:** clean stylized low-poly, contemporary architecture, warm interiors (light oak, off-white walls, charcoal accents), soft daylight. Assets come from CC0 families (section 14).
- **UI:** dark professional theme.

| Token | Hex |
|---|---|
| background | `#0E1116` |
| surface | `#161B22` |
| line | `#2A313C` |
| text | `#E8EDF2` |
| muted | `#9AA4B2` |
| accent | `#4C8DFF` |
| profit | `#3DDC97` |
| loss | `#FF5C5C` |
| warning | `#FFB547` |

- **Fonts (SIL OFL):** Inter for UI with tabular figures for numbers; JetBrains Mono for codes and identifiers.
- **Motion:** subtle, 150–250 ms ease-out. No flashy effects.
- **Boot screen:** wordmark "ENTREPRENEUR", subtitle "Multiplayer business simulation", version line, "Esc — Quit", short fade-in.

## 5. Player character and persistence

A **player account** (email and password) owns a **profile**: display name, character appearance, unlocked cosmetics, titles and badges, season history and lifetime stats (`UserAccount`, `PlayerProfile`, `PlayerStats` in `shared/models`).

Inside a season, each participant has a **person entity** (the founder) and, once founded, one **company entity** (MVP: one company per participant). Personal and company money are separate ledgers; moving money into the company is a real transaction.

| Persists across seasons | Resets every season |
|---|---|
| Account, profile, appearance | Personal cash (back to €10,000) |
| Season history and results | Company, products, employees, customers |
| Titles, badges, cosmetics | Debt, equity, cap table |
| Lifetime stats | Market state, events, rankings |

## 6. Time and seasons

### 6.1 Time model

1 tick = 1 game hour; 1 day = 24 ticks; 1 month = 30 days = 720 ticks; 1 year = 12 months = 360 days = 8,640 ticks. Tick 0 is Year 1, Month 1, Day 1, 00:00. Months and days are 1-based for display.

### 6.2 Season presets

Defined in `shared/rules/season_presets.json`.

| Preset | Game length | Real length | Tick duration |
|---|---|---|---|
| `standard` | 24 game months | 30 real days (1 game day = 1 real hour) | 150 s |
| `blitz` | 24 game months | 24 real hours | 5 s |
| `test` | configurable | no wall clock | advanced programmatically |

The scheduler computes the target tick from the wall clock and catches up missed ticks after downtime in bounded batches. Nobody can pause or accelerate a season.

### 6.3 Lifecycle and composition

States: `scheduled → open → running → ended → archived`.

- **Open:** humans register. Default capacity is 8 participants (`maxParticipants`).
- **Running:** composition is fixed at start. Empty slots are filled with AI companies (target 8 competitors in total), profiles chosen by a seeded shuffle with at least 3 distinct profiles when 3 or more AI are present. AI are never removed mid-season. No late join in the MVP (open question Q3).
- **Ended:** final ranking computed.
- **Archived:** results written to the global database, player stats updated, rewards granted. The next season is created.

### 6.4 Carry-over

Economic state resets. Account, history, victories, achievements and cosmetics carry over. A returning player starts the next season with the same endowment as everyone else; there is no economic advantage from past seasons.

## 7. Economy overview

All formulas and parameter values are in [ECONOMY_RULES.md](ECONOMY_RULES.md) and `data/`. This section describes the player-facing design.

- **Start conditions.** Each person receives a `SEASON_ENDOWMENT` of €10,000 personal capital: no employees, no customers, no debt, no product, a home office.
- **Company.** `CREATE_COMPANY` moves a chosen contribution (at least €1, at most personal cash) into the company as a `CAPITAL_CONTRIBUTION` and issues 1,000,000 founder shares. A €250 incorporation fee is paid from company cash.
- **Ledger.** Every effect on money is a balanced journal entry in integer cents. The game distinguishes revenue recognized from cash received, and expenses incurred from expenses paid. Statements shown to the player: income statement, balance sheet, direct-method cash flow.
- **Cash rule.** A payment that would make company cash negative fails; there is no overdraft in the MVP. Missed payroll hurts motivation. Obligations unpaid for 30 game days make a company insolvent; 60 days, bankrupt.
- **First industry: SaaS.** The player creates a product, sets its monthly price per account, invests in development (own developers or an outsourced budget), raises quality, picks target segments, launches, acquires customers and fights churn.
- **Segments.** Freelancers (large, price-sensitive, self-serve, card payment), small businesses (medium size, mixed card and invoice payment, a sales team helps), medium businesses (few, high price, low churn, invoice payment, sales capacity required). Each has market size, demand, price sensitivity, conversion, retention and churn. Starting values: `data/industries/`.
- **Pricing.** One monthly price per account per product. Customers choose among live products targeting their segment, plus an outside option of not buying, based on quality, price against the segment reference, brand awareness and, for B2B, sales coverage.
- **Marketing.** A daily budget per product with weights across target segments; it drives lead generation and brand awareness with diminishing returns.
- **Recruitment.** Roles: developer, sales manager, marketing specialist. Employees have salary, experience, skill, productivity and motivation. One shared candidate pool per season: companies compete for the same candidates and the best total offer wins.
- **Financing.** Investor archetypes (business angel, seed fund, growth fund) make offers when criteria are met; offers expire; accepting issues new shares and dilutes the founder. Bank loans need a revenue history, amortize monthly and carry interest. Archetype terms: `data/investors/`.
- **Events.** Market-wide or segment events (demand shifts, price pressure, talent market changes) triggered coherently from simulation state, with templates in `data/events/`. Events are public and have a start and an end.
- **Valuation.** Enterprise value from annual recurring revenue times a bounded multiple; equity value adds cash and subtracts debt. Valuation is displayed and ranked but is never confused with cash.

## 8. Competition systems

- **Shared segments.** Customers are a finite pool per segment; winning one means another does not get it.
- **Market share.** Share of active customers and of MRR per segment, computed by the simulation from the attraction model.
- **Pricing pressure.** Undercutting raises conversion and lowers margin; competitors see public prices and may react.
- **Innovation and first-mover advantage.** The first company to launch in a segment, and the company with the highest product quality, earn bonuses (brand awareness, innovation ranking).
- **Recruitment competition.** Shared candidate pool and salary offers.
- **Investors.** Investors compare companies; stronger metrics attract better offers.
- **Information.** Competitors' public information (name, public price, product quality index, market share, rank, public valuation estimate) is visible. Cash, salaries and budgets are never visible (see [MULTIPLAYER.md](MULTIPLAYER.md), visibility rules).

## 9. AI competitors overview

AI companies fill empty slots. Each AI is a participant with a profile: Growth Hacker, Financial Manager, Innovator, Aggressive Competitor or Strategic Entrepreneur. An AI observes only what a human in the same seat could see and acts by submitting the same commands through the same validation pipeline. Difficulty comes from parameters, never from rule exceptions. No LLM is used in economic logic. Details: [AI_DESIGN.md](AI_DESIGN.md).

The client shows the seat status from the server (`seats` in the participant view) in Rankings and on the Dashboard leaderboard: for example "8 companies · 1 human · 7 AI · registration closes day 14". Every limit the interface displays (incorporation fee, loan bounds and terms, agency cap and prices) is read from the view's `rules` block; the client never states a rule the server did not send.

## 10. Rankings and rewards

### 10.1 Overall ranking

Score 0–1000, weighted percentile-normalized metrics averaged over the last 3 game months:

| Metric | Weight |
|---|---|
| Founder stake value | 30% |
| Profitability (6-month operating margin) | 20% |
| Growth (MRR compound growth) | 15% |
| Market share (MRR-weighted) | 15% |
| Financial stability (runway, payroll reliability, solvency) | 10% |
| Sustainability (churn against segment average, positive cash-flow months) | 10% |

Bankrupt companies rank below all solvent ones. Debt and dilution never raise the score by themselves. A daily ranking snapshot is stored. Only server-validated data is ranked. Formulas: ECONOMY_RULES.md.

### 10.2 Secondary rankings

Highest growth, highest profitability, largest market share, best innovation (product quality index plus first-to-market bonus), best financial management.

### 10.3 Rewards

- **Titles and badges** for final rank, secondary ranking wins and milestones (first customer, first profitable month, survived a cash crunch).
- **Cosmetics:** character outfits and home-office decoration unlocked by achievements. Cosmetics are earned, never sold, and have no economic effect.
- **History:** per-season results (rank, score, key metrics) in the profile.
- Reward lists live in data files and are granted from archived results only.

## 11. UX principles

- **Two clicks.** Any key decision (price, marketing budget, hire, financing) is reachable within two clicks from the desk computer home.
- **Readable dashboards.** The home screen shows cash, runway, MRR, customers, market share and rank, each with trend. Charts have labelled axes, tabular numerals and direct values. Prefer few strong indicators over many.
- **Consequences visible.** Each command returns an explicit result; a rejected command shows a plain-language reason from its error code.
- **Notifications.** Categories: finance alerts (low runway, payroll at risk), market events, offers expiring, competitor moves, season status. Notifications are queued while offline and shown at login, prioritized, and dismissible.
- **Onboarding.** A first-season guided sequence: walk to the computer, found the company, create a product, set a price, launch. Steps are skippable and replayable from a help app; hints use real state only.
- **Accessibility.**
  - Colour-blind-safe semantics: profit and loss are never conveyed by colour alone; icons (up/down arrows, plus/minus signs) and signs accompany colour.
  - Scalable UI text (at least 80%–150%).
  - Rebindable keys for all actions.
  - Sufficient contrast against the dark theme; no flashing effects; motion can be reduced.

## 12. MVP scope

**In:** one industry (SaaS), three segments, three roles, one company per participant, home office, one street block, third-person character, desk computer OS with eight apps, server-authoritative seasons, AI competitors with five profiles, human players via account login, investors and bank loans, dynamic events, overall and secondary rankings, season archive and rewards.

**Out (MVP):** massive multiplayer, open world, multiple industries, holdings, acquisitions, stock exchange, international expansion, social features, microtransactions, mobile.

**Future candidates:** more industries, more office tiers, avatar synchronization in a shared 3D space, spectator mode, season variants, custom seasons, localization, additional investor types.

## 13. Roadmap summary

Phase 0 foundation, 1 3D prototype, 2 economic prototype, 3 multiplayer prototype, 4 AI competitors, 5 seasonal competition, 6 complete MVP, 7 release candidate. See [ROADMAP.md](ROADMAP.md).

## 14. Asset sourcing and licences

| Source | Use | Licence |
|---|---|---|
| Kenney | models, UI sprites, audio | CC0 |
| Quaternius | characters, props | CC0 |
| KayKit | characters, props | CC0 |
| Poly Haven | HDRIs, textures, models | CC0 |
| Mixamo | character animations | Adobe terms: free use in products, no redistribution of the raw assets standalone |
| Synty | optional paid packs | paid licence, only if purchased later |
| Inter | UI font | SIL OFL |
| JetBrains Mono | code font | SIL OFL |
| Kenney audio | sound effects | CC0 |

Audio is loudness-normalised: UI clips about -20 LUFS, footsteps about -24 LUFS, ambience beds -30 LUFS integrated, true peak under -1 dBTP; numbers and method in `client/assets/audio/LEVELS.md`. Other people's footsteps are 3D and distance-attenuated; the founder's steps are locked to the walk animation.

Licence terms are re-checked at import time for each asset pack; the licence file and source URL are recorded next to the imported assets and credited in the docs. Nothing paid is purchased in Phase 0.

## 15. Open design questions

| # | Question | Default for now |
|---|---|---|
| Q1 | Bankruptcy policy | One restart with remaining personal cash, ranked below all solvent companies |
| Q2 | Offline standing orders | Current settings keep running; optional marketing auto-pause threshold later |
| Q3 | Late join | Not allowed once the season is running (MVP) |
| Q4 | Seeing other players in 3D | Not in the MVP; the 3D world is client-local |
| Q5 | Season length | `standard`: 24 game months over 30 real days; `blitz` for short play; revisit after playtests |

## 16. Round 4 — the living city (2026-11-22)
One game day lasts 5 real minutes; the founder lives in a six-district city and must balance energy, physical health and mental health. Sleeping at night restores energy but the company works at reduced productivity; sport, the park and cafés restore the bars, overwork leads to exhaustion. Other founders, human or AI, are met in the street: talk, emotes, chat, friendship and rivalry from −100 to +100. Relations have concrete effects: partnerships, loans between founders, poaching employees, smear campaigns and price wars, each with a counter-move. Rules: ECONOMY_RULES §32–33, protocol: MULTIPLAYER §13–14.
