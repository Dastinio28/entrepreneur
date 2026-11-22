Status: Phase 0 — 2026-11-21 — living document

# ENTREPRENEUR — AI Competitor Design

Related: [GDD.md](GDD.md), [ARCHITECTURE.md](ARCHITECTURE.md), [MULTIPLAYER.md](MULTIPLAYER.md), [ECONOMY_RULES.md](ECONOMY_RULES.md). Profile values live in `data/ai_profiles/*.json`; company names in `data/competitors/ai_companies.json`. This document defines behaviour and the meaning of parameters, not their numbers.

## 1. Goals and principles

Goals: believable competitors that fill empty seats, differ in style, react to the market and to each other, and give humans a fair, learnable opposition.

Principles:

1. **Same rules.** An AI is a participant. It uses the same commands, validation and economy as a human. There are no AI-only rules, bonuses or hidden information.
2. **No LLM in economic logic.** Decisions are deterministic rules plus controlled randomness from a seeded stream.
3. **Difficulty through parameters only.** Never through rule exceptions.
4. **Valid by construction.** An AI never knowingly emits a command that validation would reject.
5. **Explainable.** Every decision is logged with its reasons.
6. **Deterministic.** Same season seed, same ruleset, same command history gives the same AI behaviour.

## 2. Architecture

An AI agent is a policy: a pure function from an observation (the participant view) and its own memory to a list of commands. The season runtime runs agents at step 6 of each tick, after metrics and rankings are updated, and submits their commands through the normal command pipeline.

```mermaid
sequenceDiagram
    participant S as Scheduler
    participant R as Season runtime
    participant V as View builder
    participant A as AI agent (policy)
    participant P as Command pipeline
    participant L as Ledger and state
    S->>R: advance to tick T
    R->>R: hourly, daily, monthly processes, metrics
    R->>V: build participant view (participantId, T)
    V-->>A: observation (public market + own private state)
    A->>A: score candidate actions, apply guardrails
    A-->>R: commands [source: ai] + decision log
    loop each command, in order
        R->>P: submit command
        P->>P: schema, authorization, business validation
        P->>L: execute, post journal entries
        P-->>R: accepted or rejected with code
    end
    R->>R: persist commands, decision log
```

The agent module lives in `server/src/gameplay/ai/`. It imports from `simulation` types and the view builder, never from `networking` or `persistence`. The agent returns data; it does not call the pipeline itself, so it is testable as a pure function.

## 3. Observation model

The observation is exactly the participant view a human client receives:

- Own company in full: cash, ledger-derived statements, products, customers by segment, employees, loans, offers, cap table, candidates available.
- Public market: segment market state visible to players, live products' public price and quality index, market shares, ranking positions, public events.
- Competitors: public views only. Never cash, salaries, budgets or private offers.
- Calendar: tick, game date, remaining time.

No hidden information. The observation builder is the same function used for human clients; a test asserts that the AI observation type cannot contain private competitor fields.

## 4. Decision cadence

| Cadence | When | What |
|---|---|---|
| Daily review | At the AI's `dailyReviewHour` (0–23), once per game day | Tactical: pricing nudges, marketing budget, hiring, offers, expiry checks |
| Monthly strategy review | Hour 0 of the first day of a month, after monthly processes | Strategic: segment focus, new product, R&D share, financing |
| Emergency mode | Any tick when a trigger fires (runway below `minRunwayMonths` threshold, payroll at risk, sharp customer loss) | Immediate defensive review, then back to normal cadence |

`reactionDelayHours` delays reactions to observed competitor changes: a change seen at tick T is eligible for response at T + `reactionDelayHours`. Review hours differ per AI (derived from the profile and a seeded offset) so that AI do not act simultaneously.

## 5. Decision framework

Each review follows the same steps:

1. **Generate candidates.** Enumerate the valid actions available now: create or launch a product, change a price within bounds, set marketing budget and weights, hire a candidate, change a salary, fire an employee, request financing, accept or decline an offer, set outsourced development budget, do nothing. Candidates are generated from legal parameter ranges taken from the same constants the validators use.
2. **Pre-filter with guardrails.** Drop candidates that would break a guardrail (below).
3. **Score.** Utility of a candidate = Σ over objectives of `weight × expected normalized effect`, using the profile's `weights` (growth, profitability, quality, marketShare, cashSafety; basis points summing to 10,000). Expected effects come from simple deterministic forecasts on the observation (for example, projected 3-month cash after a hire, expected lead change from a budget change). Forecasts may use floats transiently; scores are quantized to integers before comparison so ties and replays are deterministic.
4. **Add controlled noise.** A bounded perturbation drawn from the AI's own RNG stream breaks near-ties and avoids lockstep behaviour; its magnitude depends on `riskTolerance`, never on the human's position.
5. **Select.** Take the highest-scoring candidates in order, re-checking guardrails after each one against the projected state, up to a per-review action cap.
6. **Emit.** Return the commands and the decision log.

### Guardrails

- **Runway.** Projected runway never goes below `minRunwayMonths` as a result of an action (hires, marketing, development spend).
- **Burn.** Monthly burn after the action stays payable from cash plus expected collections.
- **Hiring caps.** At most a small number of hires per review and a headcount ceiling that grows with revenue; a hire requires affordability for at least the minimum runway including the recruitment fee.
- **Marketing cap.** Daily marketing spend times 30 never exceeds `maxMarketingShareOfRevenueBp` of recent monthly revenue (a fixed small allowance applies before the first revenue).
- **Financing sanity.** Loans only when projected repayment is covered; equity offers weighed against dilution by `financingAppetite`.
- **Validity.** Before emitting, run the same business-validation functions the pipeline uses in dry-run mode. A command that would be rejected is dropped from the list and counted in a diagnostic metric (it must stay at zero in tests).

## 6. The five profiles

Parameters (integers, from the brief; files in `data/ai_profiles/<id>.json`):

| Parameter | Meaning |
|---|---|
| `weights` {growth, profitability, quality, marketShare, cashSafety} | Objective weights in bp, sum 10,000 |
| `minRunwayMonths` | Minimum projected runway the AI accepts |
| `maxMarketingShareOfRevenueBp` | Ceiling of marketing spend as share of revenue |
| `pricingStanceBp` | Target price relative to the segment reference; 10,000 = at reference |
| `rdShareBp` | Share of the budget directed at development and quality |
| `hiringAggressiveness` (0–100) | Willingness to hire ahead of revenue |
| `riskTolerance` (0–100) | Acceptance of volatile actions; scale of decision noise |
| `financingAppetite` (0–100) | Willingness to raise equity or borrow |
| `reactionDelayHours` | Delay before reacting to competitor changes |
| `adaptivity` (0–100) | Speed and strength of strategy changes after regime detection |
| `dailyReviewHour` (0–23) | Hour of the daily review |

Behaviours:

- **Growth Hacker.** Maximizes customer growth: prices below reference, heavy marketing near the cap, hires sales and marketing early, accepts equity financing readily, thin cash buffer within guardrails (`minRunwayMonths` 1 since round 3: it burns almost to the floor and sometimes misses a payroll). Weak on profitability early; strong on market share.
- **Financial Manager.** Protects cash: high minimum runway, prices at or above reference, low marketing share, slow careful hiring, avoids debt unless clearly covered. Slow growth, robust survival, good financial-management ranking.
- **Innovator.** Invests in product quality: high `rdShareBp`, developers first, launches with higher quality, prices at or above reference for the quality delivered. Targets first-mover positions in underserved segments. Slower to revenue.
- **Aggressive Competitor.** Watches rivals: low `reactionDelayHours`, matches or undercuts competitor prices in contested segments, raises marketing in segments where a rival gains share, bids higher for contested candidates. Tolerates thin margins (`minRunwayMonths` 1.5 since round 3); vulnerable to its own price wars and to cash shocks, which the distress reflex (section 8) bounds.
- **Strategic Entrepreneur.** Balanced weights and high `adaptivity`; adjusts its strategy by detecting market regimes (section 7).

## 7. Strategic Entrepreneur adaptation

The Strategic Entrepreneur runs a regime detector at each monthly review over public observations. Regimes are deterministic classifications from thresholds on observed series:

| Regime | Signals | Response |
|---|---|---|
| Price war | Median public price in a segment fell materially over recent months while the number of live products rose or share volatility is high | Stop competing on price; shift focus to quality and to a less contested segment; protect runway |
| Downturn | Segment demand modifier below baseline or a demand event active; own lead rate falling | Cut marketing and hiring, raise cash safety weight, delay launches, defer financing unless cheap |
| Under-served segment | Few live products targeting a segment relative to its potential customers, or weak average quality | Create or retarget a product toward it; raise marketing weight there; pursue first-mover |
| Normal | None of the above | Baseline weights |

On regime change the agent blends from the current weights toward a regime-specific weight profile at a speed set by `adaptivity`. Regime-specific weight profiles are part of the profile data, not code constants. Detection uses hysteresis (a regime must persist for a minimum number of reviews before it is left) to prevent flapping.

## 8. Distress handling

Distress states are derived from the AI's own view: runway below `minRunwayMonths`, payroll at risk next month, or obligations overdue. Escalation:

1. **Early warning.** Freeze new hires and new spending campaigns; reduce marketing toward a floor.
2. **Cost response.** Cut discretionary spend; lower or stop outsourced development; if payroll is at risk, consider firing the lowest-value employees (severance is a cost and is included in the projection).
3. **Revenue response.** Adjust price toward better conversion if margins allow.
4. **Financing response.** Request financing or accept an open offer, scaled by `financingAppetite`; a loan is considered only if the repayment is covered.
5. **Survival mode.** Keep minimal operations; no new commitments.

**Implemented (round 3).** Two rules make crunches and recoveries happen without frequent bankruptcies. (1) *Payroll
cushion*: before a hire an AI needs cash above `monthlyPayroll x minRunwayMonths / 4 + 3 x the new salary`, a gross
cushion that does not depend on revenue (net runway is 99 months for a break-even company that holds one week of cash). The
financial manager keeps 2.25 months of payroll and essentially never misses one; the growth hacker keeps a quarter of a
month. (2) *Distress reflex*: every day, an AI whose payroll or loan instalment is overdue sets every marketing budget and
the outsourcing budget to zero and takes no other decision until the arrears are paid, so the cash on hand goes to the
arrears (ECONOMY_RULES 21). Over 200 seeds a missed payroll happens in about three quarters of the AI-only seasons
(mostly growth hackers and aggressive competitors, hit by the shock events of ECONOMY_RULES 22.4) and no AI went
bankrupt (target at most 10%).

A bankrupt AI follows the same bankruptcy policy as humans (GDD question Q1). Distress behaviour never uses cash it does not have: the no-overdraft rule and validation apply.

## 9. Reactions to competitors

An AI observes public competitor data each daily review: price, quality index, market share, rank, launches, events. Reactions are rules gated by `reactionDelayHours` and `adaptivity`:

- Competitor cuts price in a shared segment: Aggressive Competitor matches or undercuts within margin limits; Financial Manager holds; Growth Hacker raises marketing; Innovator holds price and accelerates quality; Strategic Entrepreneur classifies the regime first.
- Competitor launches a higher-quality product: raise development effort, reconsider price.
- Competitor gains share quickly: raise marketing weights in that segment within caps.
- Candidate pool contested: raise offers only within hiring guardrails.

An AI never reacts to information it cannot see.

## 10. Difficulty and naming

- **Difficulty** is set through profile parameters (for example a higher `adaptivity`, a shorter `reactionDelayHours`, a tighter `minRunwayMonths` combined with better forecasting depth) and the mix of profiles in a season. It is never set by rule exceptions: no free money, no extra information, no lower costs.
- **Naming.** AI company and founder display names come from `data/competitors/ai_companies.json`. All names are fictional, with no real companies, brands or people. Names are drawn without replacement by seeded shuffle; AI participants are labelled as AI in the participant list, never disguised as humans.

## 11. Determinism

Each AI draws randomness from its own stream `ai:<participantId>`, derived from the season seed (see ARCHITECTURE.md, determinism). Adding or removing a human participant does not change another AI's random sequence, because streams are keyed by participant id and seeded independently. The agent code reads no wall clock and no global state. Given the same observation and memory, it returns the same commands. AI commands are logged in the command log like human commands (`source: ai`); replay re-applies them from the log rather than re-running the agent, so agent code changes do not corrupt old seasons.

## 12. Explainability

Each review writes a decision log entry: `{participantId, tick, reviewKind (daily|monthly|emergency), regime?, candidates considered with scores, guardrails that excluded candidates, chosen commands, reason codes, rng draws used}`. Reason codes are stable identifiers (for example `RUNWAY_GUARD`, `PRICE_MATCH`, `UNDERSERVED_SEGMENT`). The log is stored in the season database (`events_log`), available to admin tooling and tests, and never shown to players during a season (it would reveal private state); after archive, summaries may be shown.

## 13. Testing plan

| Test | Method |
|---|---|
| Constraints respected | Property tests (fast-check) over random valid observations: runway, burn, hiring caps and marketing cap never violated by emitted commands |
| No rejected-command spam | Over full AI-only seasons, the count of commands rejected by the pipeline is zero; any drop by dry-run validation is counted and bounded |
| Determinism | Same seed and ruleset run twice: identical command logs, decision logs and final state hash; different seeds differ |
| Stream independence | Adding a human participant does not change AI random draws |
| Visibility | Observation type and builder tests: no private competitor fields reach the agent |
| Profile behaviour | Scenario tests per profile (price cut by a rival, cash crunch, under-served segment, price war) assert the expected family of commands |
| Distress | Forced low-cash scenarios: no overdraft attempts, escalation order respected |
| Batch seasons for balance | Many AI-only seasons across seeds and presets (`test` preset): distribution of outcomes per profile, bankruptcy rates, MRR at month 24 against calibration targets in ECONOMY_RULES.md |
| Fairness metrics | No profile wins or goes bankrupt far outside the target band; rank variance per seat position; at least one cash crunch per season in most runs; an inactive company decays |
| Data validation | Every `data/ai_profiles/*.json` parses with its zod schema; weights sum to 10,000 |


## Balancing note (decided by default, night of 22/11)

The Strategic Entrepreneur used to open on the least crowded segment alone, which put it on small businesses at €49 with no team and about 20 customers after two years. It now opens on freelancers plus the most attractive other segment that does not require a sales team, priced at the market. Over seeds demo, a and b it ends with about 830 customers instead of about 20, mid-table rather than last. Innovators also buy outsourced development (€3,000 a month) while their runway allows it.

## Balancing note (round 3, economy track)

Cash crunches, scripted players and rank: see ECONOMY_RULES 28.4. The AI side changed in three ways: the two risky profiles
accept 1 to 1.5 months of runway (the schema accepts decimals), every profile keeps a gross payroll cushion before
hiring, and all of them stop discretionary spending as soon as payroll is overdue. A stand-in AI for an unclaimed seat
uses a profile and company identity drawn from the season seed and starts playing when the registration window closes
(ECONOMY_RULES 31).
