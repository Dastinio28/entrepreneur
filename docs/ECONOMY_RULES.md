Status: Phase 0 — 2026-11-21 — living document

# ENTREPRENEUR — Economy rules

Authoritative specification of the simulated economy, ruleset version 1. Code, data files and tests must agree with this document; when they disagree, fix the disagreement in the same change. Values marked "(tunable)" are first estimates to be calibrated by batch simulation (section 28). Every parameter named here lives in a data or rules file listed in section 29; nothing economic is hard-coded in the simulation.

Contents: 1 Principles · 2 Units and numeric conventions · 3 Time model and tick processing order · 4 Entities and season endowment · 5 Capital contribution and incorporation fee · 6 Ledger · 7 Chart of accounts · 8 Transaction types · 9 Statements and KPIs · 10 Accrual versus cash · 11 Company and cap table · 12 SaaS product development and quality · 13 Market model · 14 Marketing · 15 B2B sales capacity · 16 Employees · 17 Operating costs · 18 Financing · 19 Valuation · 20 Income tax · 21 Insolvency and bankruptcy · 22 Dynamic events · 23 Rankings · 24 Anti-exploit rules · 25 Command timing · 26 Determinism · 27 Worked examples · 28 Calibration targets and verification · 29 Parameter index · 30 Invariants enforced by tests.

## 1. Principles

1. **Server authoritative.** The client never computes or mutates economic state; it displays server snapshots.
2. **One ledger.** Every movement of money is a balanced double-entry journal entry. Balances, statements and KPIs are derived from the ledger and from simulation state, never stored as independent truth.
3. **Integers only in bookkeeping.** Money is integer cents; ratios are basis points. Floating point appears only transiently inside behavioural formulas and is quantized before it is stored, compared or posted.
4. **Deterministic.** Same ruleset, same seed, same ordered command log: identical season. No wall clock and no `Math.random()` inside the simulation.
5. **Same rules for everyone.** Human players and AI companies use the same commands, validation and formulas. No LLM touches economic logic.
6. **Accrual accounting.** Revenue is recognized when billed, expenses when incurred; cash moves when paid. A profitable company can run out of cash.
7. **Valuation is not cash.** Valuation is a model output used for investors and rankings; it never creates cash.
8. **No overdraft.** A cash outflow that would make company cash negative does not happen (rejected, skipped or capped, depending on the rule).
9. **Nothing hidden.** Every parameter that shapes the economy is in a versioned data file; players can learn the rules by playing and by reading this document.
10. **English only.** All text, names and data are English; money is shown as `€10,000.00` and `-€1,234.56`.

## 2. Units and numeric conventions

| Quantity | Unit | Suffix | Example |
|---|---|---|---|
| Money | integer cents (branded `Cents`, safe integer) | `…Cents` | `1000000` = €10,000.00 |
| Ratio, rate, share | basis points, 1 bp = 1/10,000 | `…Bp` | `290` = 2.90% |
| Small probability | parts per million | `…Ppm` | `1500` = 0.15% |
| Fractional quantity (customers, development points, leads) | milli-units, integers ×1000 | `…Milli` | `1500` = 1.5 |
| Time | ticks (1 tick = 1 game hour) | `…Tick` | `720` = 1 game month |

**Rounding.** Every rational-to-integer conversion rounds half to even (banker's rounding) using integer arithmetic; intermediates that may exceed 2^53 use BigInt. `roundHE(n / d)` below means that operation.

**Splitting.** A total split into parts uses the largest-remainder method: floor shares, then distribute the leftover cents one each to the parts with the largest remainders (ties to the lowest index). The parts sum exactly to the total.

**Even spreading over a period.** An amount `M` spread over `n` periods posts `floor(M·k / n) − floor(M·(k−1) / n)` in period `k` (1-based). The parts sum exactly to `M`. Used for daily payroll (n = 30) and hourly marketing (n = 24).

**Carry.** Quantities that grow fractionally (new customers, churned customers) accumulate in milli-unit carries on the state; only whole units (`floor(carry / 1000)`) change integer counts and the remainder stays in the carry.

**Transient floats.** Allowed only for the logit, `ln`, `exp` and `pow` in market and churn formulas. Their results are quantized immediately (ppm or milli-units, `floor` toward zero unless stated). Determinism holds for one server build on one Node version.

**Clamp.** `clamp(x, lo, hi)` returns `lo` if `x < lo`, `hi` if `x > hi`, else `x`.

**Scored mapping.** `score(v, floor, ceiling) = clamp(roundHE((v − floor) · 10000 / (ceiling − floor)), 0, 10000)`. A `ceiling` below `floor` inverts the scale (lower is better). Used by investor criteria and loan risk.

## 3. Time model and tick processing order

- 1 tick = 1 game hour; 1 day = 24 ticks; 1 month = 30 days = 720 ticks; 1 year = 12 months = 360 days = 8,640 ticks. Tick 0 is Year 1, Month 1, Day 1, 00:00 (months and days are 1-based for display). A 24-month season has 17,280 ticks (`endTick`).
- Presets (`shared/rules/season_presets.json`): `standard` 150,000 ms per tick (24 game months in 30 real days, 1 game day = 1 real hour); `blitz` 5,000 ms per tick (24 game months in 24 real hours); `test` has no wall clock and is advanced programmatically.
- The scheduler targets `floor((now − startedAt) / msPerTick)`, capped at `endTick`; missed ticks after downtime are caught up in bounded batches. Nobody can pause or accelerate a season.
- Definitions for tick `T`: `h = T mod 24` (hour), `T` is a *day boundary* when `h = 0`, a *month boundary* when `T mod 720 = 0` and `T > 0`, a *year boundary* when `T mod 8640 = 0` and `T > 0`.

### Processing order of tick T

Commands are applied before tick `T` starts (section 25). Then, in this exact order:

1. **Hourly processes** (every tick), for each company in ascending company id:
   1. resolve pending hire offers (section 16.6);
   2. post marketing spend for this hour (14.1);
   3. generate prospects, evaluate choice, convert customers, run the B2B pipeline (13, 15).
2. **Daily processes** (day boundary, `h = 0`), per company, in this order:
   1. churn (13.7);
   2. hosting cost accrual (17.1);
   3. payroll accrual (16.8);
   4. outsourced development posting and development progress, obsolescence, quality update (12);
   5. billing accumulators (10.1);
   6. awareness update (14.2);
   7. employee motivation and resignations (16.5);
   8. candidate pool refresh (16.6);
   9. financing evaluation of pending requests and retry of overdue payments (18, 21);
   10. event expiry, then event trigger (22);
   11. insolvency and bankruptcy checks (21).
3. **Monthly processes** (month boundary), per company, in this order:
   1. subscription billing: card payments and invoices (10.1);
   2. accounts receivable collections and write-offs (10.2);
   3. payroll payment (10.3);
   4. loan installments: interest then principal (18.4);
   5. accounts payable payments (10.4);
   6. software and tools purchase (17.2);
   7. income tax payment if due (20);
   8. offer status expiry (18.5);
   9. segment pool growth and quality expectation drift (13.8);
   10. monthly KPI snapshot (9).
4. **Yearly processes** (year boundary): income tax accrual (20).
5. **Metrics**: KPI refresh, valuation (19), and at day boundaries the daily ranking snapshot (23).
6. **AI agents** whose `dailyReviewHour` equals `h` (plus their reaction delay) decide and submit commands. These commands are applied before tick `T + 1`.

At `endTick` steps 3 to 5 run once more (final billing, final accruals, final snapshot) and the season is closed; steps 1, 2 and 6 do not run.

## 4. Entities and season endowment

- A **person** entity is created for each participant (the founder). A **company** entity is created when the participant founds one (MVP: at most one company per participant). Entity kinds are `person` and `company`; the accounts each kind may use are in section 7.
- **Season endowment.** At tick 0 every person receives `startingCapitalCents` = **€10,000** (`1000000` cents) through a `SEASON_ENDOWMENT` entry: Dr 1000 Cash / Cr 3900 Owner equity. Nobody starts with employees, customers, debt, a product or a company; the founder has a home office with no rent.
- **Personal and company money are separate.** Personal cash cannot pay company costs and the reverse. Money moves between them only through capital contribution (section 5). The MVP has no dividends or founder salary.
- Personal invariant: for a person entity, `Cash + Investments in shares = Owner equity` at all times. The investment is carried at cost; the market value of the stake is a valuation output (section 19), not a ledger item.

## 5. Capital contribution and incorporation fee

`CREATE_COMPANY {name, contributionCents}` runs these steps atomically:

1. Validate: the actor has no company yet; `contributionCents ≥ max(minContributionCents, incorporationFeeCents)`; `contributionCents ≤` founder personal cash. The fee must be payable from the company's opening cash, so the effective minimum contribution is the incorporation fee (€250) even though the nominal minimum is €1 (`minContributionCents` = 100); the rejection code is `CONTRIBUTION_BELOW_FEE`.
2. Post `CAPITAL_CONTRIBUTION` (4 lines over 2 entities): person Dr 1800 Investments in shares / Cr 1000 Cash; company Dr 1000 Cash / Cr 3000 Share capital.
3. Issue `founderShares` = **1,000,000** shares to the founder.
4. Post `INCORPORATION_FEE` (`incorporationFeeCents` = **€250**): company Dr 6900 Other operating expenses / Cr 1000 Cash.

`TOP_UP_CAPITAL {amountCents}` posts another `CAPITAL_CONTRIBUTION` for `amountCents ≤` founder personal cash. If the founder owns 100% of the shares, no new shares are issued. Otherwise new shares are issued to the founder at the last round price per share (section 11.3), so existing investors are not diluted by a cheap top-up. Every equity contribution credits 3000 Share capital in the MVP; 3100 Share premium and 3200 Retained earnings are reserved (net income is computed from P&L accounts; there are no closing entries in the MVP).

## 6. Ledger

### 6.1 Entry structure

A journal entry is `{id, seasonId, tick, type, memo, causeId, lines[]}`; a line is `{entityId, accountCode, debitCents, creditCents}`. Entry ids are `je_<n>` from a per-season counter. `causeId` links an entry to the command, process or entry that caused it (a command id, a process name with tick, or the reversed entry id).

### 6.2 Invariants of every entry

- At least 2 lines.
- On each line exactly one of `debitCents`, `creditCents` is greater than zero; both are safe integers.
- **For each entity** appearing in the entry, `Σ debit = Σ credit`. A two-entity entry (capital contribution) therefore balances per entity.
- Every account is allowed for the entity kind (`entityKinds` in `shared/constants/accounts.ts`).
- `type` is one of the 23 transaction types of section 8.
- Posting is atomic: all lines of an entry commit together or not at all, and the commit includes the state change that caused it.

### 6.3 Immutability and reversals

Entries are never edited or deleted. A correction posts a `REVERSAL` entry whose lines mirror the original with debit and credit swapped, `causeId` set to the original entry id, and the cash-flow category inherited from the original. An entry can be reversed at most once, and a reversal cannot itself be reversed (post a new corrective entry instead). Players cannot post reversals; only server maintenance tools can, and each reversal is logged.

### 6.4 Balances

The balance of an account for an entity is `Σ debit − Σ credit` for debit-normal accounts and `Σ credit − Σ debit` for credit-normal accounts, over entries up to a tick. Company cash must never be negative.

## 7. Chart of accounts

Exactly `shared/constants/accounts.ts`. Codes are stable and never renumbered.

| Code | Name | Type | Normal balance | Statement group | Entity kinds |
|---|---|---|---|---|---|
| 1000 | Cash | asset | debit | assets | person, company |
| 1100 | Accounts receivable | asset | debit | assets | company |
| 1800 | Investments in shares | asset | debit | assets | person |
| 2000 | Accounts payable | liability | credit | liabilities | company |
| 2100 | Accrued payroll | liability | credit | liabilities | company |
| 2200 | Income tax payable | liability | credit | liabilities | company |
| 2500 | Loans payable | liability | credit | liabilities | company |
| 3000 | Share capital | equity | credit | equity | company |
| 3100 | Share premium (reserved) | equity | credit | equity | company |
| 3200 | Retained earnings (reserved) | equity | credit | equity | company |
| 3900 | Owner equity | equity | credit | equity | person |
| 4000 | Subscription revenue | revenue | credit | revenue | company |
| 4900 | Other income | revenue | credit | other_income | company |
| 5000 | Hosting and infrastructure | expense | debit | cost_of_revenue | company |
| 5100 | Payment processing fees | expense | debit | cost_of_revenue | company |
| 6000 | Salaries | expense | debit | operating_expenses | company |
| 6100 | Employer payroll costs | expense | debit | operating_expenses | company |
| 6200 | Marketing | expense | debit | operating_expenses | company |
| 6300 | Recruitment | expense | debit | operating_expenses | company |
| 6400 | Office and rent | expense | debit | operating_expenses | company |
| 6500 | Software and tools | expense | debit | operating_expenses | company |
| 6600 | Outsourced development | expense | debit | operating_expenses | company |
| 6700 | Bad debt | expense | debit | operating_expenses | company |
| 6800 | Severance | expense | debit | operating_expenses | company |
| 6900 | Other operating expenses | expense | debit | operating_expenses | company |
| 7000 | Interest expense | expense | debit | interest_expense | company |
| 8000 | Income tax expense | expense | debit | income_tax | company |

Notes: 4900 Other income has no source in ruleset 1 (reserved for future grants and refunds). 6400 Office and rent is posted at `homeOfficeRentMonthlyCents` = 0 in the MVP, so no entry is ever created; it exists for the later office upgrade.

## 8. Transaction types

Exactly the 23 types of `shared/constants/transaction-types.ts`. "Entity" is the company unless stated. Cash-flow category is the category of the entry's cash lines (reversals inherit it).

| Type | Debit lines | Credit lines | Posted | Cash-flow category |
|---|---|---|---|---|
| `SEASON_ENDOWMENT` | person: 1000 Cash | person: 3900 Owner equity | tick 0, once per person | financing |
| `CAPITAL_CONTRIBUTION` | person: 1800 Investments in shares; company: 1000 Cash | person: 1000 Cash; company: 3000 Share capital | on `CREATE_COMPANY` and `TOP_UP_CAPITAL` | financing |
| `INCORPORATION_FEE` | 6900 Other operating expenses | 1000 Cash | on `CREATE_COMPANY`, after the contribution | operating |
| `SUBSCRIPTION_CARD_PAYMENT` | 1000 Cash (gross − fee); 5100 Payment processing fees (fee) | 4000 Subscription revenue (gross) | monthly billing, per company and segment with card revenue | operating |
| `SUBSCRIPTION_INVOICE` | 1100 Accounts receivable | 4000 Subscription revenue | monthly billing, per company and segment with invoiced revenue | operating |
| `AR_COLLECTION` | 1000 Cash | 1100 Accounts receivable | monthly, for invoices due | operating |
| `AR_WRITE_OFF` | 6700 Bad debt | 1100 Accounts receivable | monthly, at the due date, for the uncollectible share | operating |
| `PAYROLL_ACCRUAL` | 6000 Salaries; 6100 Employer payroll costs | 2100 Accrued payroll | daily | operating |
| `PAYROLL_PAYMENT` | 2100 Accrued payroll | 1000 Cash | monthly (and daily retry when overdue) | operating |
| `MARKETING_SPEND` | 6200 Marketing | 1000 Cash | hourly | operating |
| `HOSTING_ACCRUAL` | 5000 Hosting and infrastructure | 2000 Accounts payable | daily | operating |
| `AP_PAYMENT` | 2000 Accounts payable | 1000 Cash | monthly (and daily retry when overdue) | operating |
| `SOFTWARE_TOOLS` | 6500 Software and tools | 1000 Cash | monthly | operating |
| `RECRUITMENT_FEE` | 6300 Recruitment | 1000 Cash | when a hire offer is accepted | operating |
| `SEVERANCE` | 6800 Severance | 1000 Cash | on `FIRE_EMPLOYEE` | operating |
| `OUTSOURCED_DEVELOPMENT` | 6600 Outsourced development | 1000 Cash | daily | operating |
| `EQUITY_ROUND` | 1000 Cash | 3000 Share capital | on `ACCEPT_OFFER` for an equity offer | financing |
| `LOAN_DRAWDOWN` | 1000 Cash | 2500 Loans payable | on `ACCEPT_OFFER` for a loan offer | financing |
| `LOAN_REPAYMENT` | 2500 Loans payable | 1000 Cash | monthly, principal part of the installment | financing |
| `INTEREST_EXPENSE` | 7000 Interest expense | 1000 Cash | monthly, interest part of the installment | operating |
| `INCOME_TAX_ACCRUAL` | 8000 Income tax expense | 2200 Income tax payable | yearly | operating |
| `INCOME_TAX_PAYMENT` | 2200 Income tax payable | 1000 Cash | `paymentDelayDays` after the accrual | operating |
| `REVERSAL` | mirror of the reversed entry (credits become debits) | mirror of the reversed entry | server maintenance only | inherited |

Remarks:

- An amount of zero is never posted: a process whose amount rounds to zero creates no entry.
- `SUBSCRIPTION_CARD_PAYMENT` posts one entry per company and segment: gross = `card share of billed revenue`; fee = `roundHE(gross · cardFeeBp / 10000)`; the cash line is `gross − fee`.
- Entries caused by a command are stamped with the command's `appliedAfterTick`; entries caused by a process are stamped with the tick being processed.
- Where a table row says "daily" for payments (payroll, AP), the daily run only retries *overdue* balances (section 21).

## 9. Statements and KPIs

All statements are computed per company from the ledger for a period `[from, to]` of ticks. Revenue and costs are posted as described in section 8, so mid-month views show costs incurred so far but subscription revenue only up to the last billing; the client labels the open month "month to date" and ranking and valuation inputs use completed months and MRR (never partial-month ledger revenue).

### 9.1 Income statement

- Revenue = credits − debits on 4000. Other income = same on 4900.
- Cost of revenue = 5000 + 5100. **Gross profit = Revenue − Cost of revenue.** Gross margin (bp) = `roundHE(gross profit · 10000 / revenue)` (0 when revenue is 0).
- Operating expenses = 6000 + 6100 + 6200 + 6300 + 6400 + 6500 + 6600 + 6700 + 6800 + 6900.
- **Operating profit = Gross profit − Operating expenses.** Operating margin (bp) = `roundHE(operating profit · 10000 / revenue)`.
- Pre-tax profit = Operating profit + Other income − Interest expense (7000).
- **Net income = Pre-tax profit − Income tax expense (8000).**

### 9.2 Balance sheet

- Assets = 1000 + 1100 (+ 1800 for persons). Liabilities = 2000 + 2100 + 2200 + 2500. Equity = 3000 + 3100 + 3200 + 3900 + **cumulative net income** (net income of all periods up to `to`; no closing entries).
- Identity that must always hold: `Assets = Liabilities + Equity`.

### 9.3 Cash flow (direct method)

Cash movements are the lines on account 1000, grouped by the `CASH_FLOW_CATEGORY` of their entry type: operating, investing (empty in ruleset 1) and financing. Net cash flow = inflows − outflows; opening cash + net cash flow = closing cash.

### 9.4 SaaS KPIs

Let `active(p,s)` be active customers of product `p` in segment `s`, and `price(p)` its monthly price.

| KPI | Formula |
|---|---|
| MRR (cents) | `Σ_p Σ_s active(p,s) · price(p)` |
| ARR | `12 · MRR` |
| Smoothed MRR | mean of the daily MRR over the last `mrrSmoothingDays` (30) days |
| ARPA | `roundHE(MRR / Σ active)` |
| Monthly churn (customers, bp) | `roundHE(customers churned in the month · 10000 / customers at month start)`; 0 when none at start |
| Revenue churn (bp) | same with MRR lost to churn over MRR at month start |
| CAC (cents) | `roundHE((MARKETING_SPEND in the month + salaries and employer costs of sales managers and marketing specialists in the month) / new customers in the month)`; undefined when no new customer |
| LTV (cents) | `roundHE(ARPA · grossMarginBp / churnBp)` (both bp, so the 10,000 cancels); undefined when churn is 0 |
| LTV/CAC | `LTV / CAC` reported to one decimal |
| Burn (cents per month) | `max(0, −mean monthly net cash flow of operating + investing categories over the last burnWindowMonths (3) completed months)`, fewer months if fewer exist |
| Runway (months) | `cash / burn`, capped at `runwayCapMonths` (99); equal to the cap when burn is 0 |
| Payroll reliability (bp) | share of payroll payment runs in the last 6 months that paid the full accrued balance on time |
| Market share (bp) | `roundHE(company MRR · 10000 / Σ MRR of all companies)`; per-segment share uses segment MRR and segment customers |

## 10. Accrual versus cash

### 10.1 Billing (monthly)

Each day boundary adds `active(p,s) · price(p)` to the product-segment billing accumulator (in cents-thirtieths, exact). At the month boundary the billed amount is `B = roundHE(accumulator / 30)` per product and segment, then the accumulator resets. Customers acquired mid-month therefore pay pro rata for the days they were active, and price changes apply from the day they are made.

Per segment, with `cardShareBp` (card) and the rest invoiced:

- **Card portion** `C = roundHE(B · cardShareBp / 10000)`: one `SUBSCRIPTION_CARD_PAYMENT` — cash received immediately net of the 2.9% fee; revenue recognized at gross.
- **Invoice portion** `I = B − C`: one `SUBSCRIPTION_INVOICE` — revenue recognized, an accounts receivable item created with due tick `T + invoiceTermDays · 24`.

Revenue is recognized at billing for the service delivered in the month just ended.

### 10.2 Accounts receivable

At each month boundary, every receivable item with due tick `≤ T` is settled: `writeOff = roundHE(I · badDebtBp / 10000)` (`AR_WRITE_OFF`, Dr 6700 / Cr 1100) and `collected = I − writeOff` (`AR_COLLECTION`, Dr 1000 / Cr 1100). Because collection runs only at month boundaries, net 30 invoices (small businesses) are collected 30 days after billing and net 45 invoices (medium businesses) 60 days after billing. `badDebtBp` is the expected uncollectible share applied deterministically (no randomness) and is modified by events (section 22). Medium-business cash therefore arrives two months after the service: growth consumes cash even when profitable.

### 10.3 Payroll

Payroll is accrued daily (16.8) and paid at the month boundary: `PAYROLL_PAYMENT` for the whole `2100` balance, capped at available cash (section 21 for what happens when cash is short).

### 10.4 Accounts payable

Hosting is accrued daily to 2000 and the provider bills monthly with a 30-day term: at month boundary `T`, the balance of hosting accruals posted *before* `T − 720` is due and paid (`AP_PAYMENT`). About 30 to 60 days of hosting cost therefore sit in accounts payable. A payment is capped at available cash; an unpaid remainder is overdue.

### 10.5 Cash basis items

Marketing, outsourced development, recruitment fees, severance, software and tools, interest and incorporation fee are paid in cash when incurred (no payable). Income tax and loan principal follow their own schedules (sections 18 and 20).

## 11. Company and cap table

### 11.1 Company

`Company {id, name, founderEntityId, industryId, status active|insolvent|bankrupt, foundedTick, sharesOutstanding, capTable[{holderEntityId, shares}], office home_office}`. The cap table lists the founder and one holder per investor round (`investor_<archetypeId>_<n>`); shares are integers and `Σ shares = sharesOutstanding` always.

### 11.2 Dilution mathematics

Let `S` be shares outstanding before a round, `I` the investment, `V` the pre-money valuation, all in the same units. Then:

- price per share (cents) = `V / S` (kept as the rational `V/S`; displayed rounded to 4 decimals);
- new shares `N = roundHE(I · S / V)` (BigInt);
- post-money = `V + I`; investor ownership = `N / (S + N)`; a founder holding `F` shares owns `F / (S + N)` afterwards;
- the investor's stake never exceeds the archetype's `maxStakeBp`, because the offered amount is capped at `I_max = floor(V · maxStakeBp / (10000 − maxStakeBp))`.

The cash raised is posted as `EQUITY_ROUND` and increases equity value by `I`, so a round priced at or below the model valuation can never raise the founder's stake value (section 24).

### 11.3 Last round price

`lastRoundPricePerShare = V / S` of the most recent equity round. Before any outside round the founder owns 100% and no shares are issued, so no price is needed. `TOP_UP_CAPITAL` with outside holders issues `roundHE(amountCents · S / V_last)` new shares, where `V_last` is the pre-money valuation of the last round (so the price per share is the last round's); the founder's own contribution is valued at that price.

## 12. SaaS product development and quality

Data: `data/products/saas_product.json`.

### 12.1 Products

A company can hold up to `maxProductsPerCompany` (3, tunable) non-retired products. `CREATE_PRODUCT` starts a product `in_development` with 0 development points (free). A product has one monthly price per account, within `[minPriceCents, maxPriceCents]` (€1 to €2,000), applied to every segment it targets. `LAUNCH_PRODUCT` requires quality ≥ `launchThresholdQualityPoints` (150), a price and at least one target segment.

### 12.2 Development points

Each product keeps a stock of development points (milli-points). Daily, a company produces development output from three sources and splits it equally across its non-retired products (largest remainder in milli-points):

- **Founder:** `founder.devPointsPerDayMilli` = 6,000 (6 points per day), always available (tunable).
- **Developers:** `roundHE(basePointsPerDayMilli · productivityBp / 10000)` per developer, with `basePointsPerDayMilli` = 12,000 and productivity from 16.2. A reference developer (skill 50, 5 years, motivation 70) yields about 9.9 points per day, 300 per month.
- **Outsourced development:** with a monthly budget `B`, the company pays `B` spread evenly per day (`OUTSOURCED_DEVELOPMENT`, cash, daily); points are bought at marginal tier prices: 3,000 cents (€30) per point up to €3,000 of monthly budget, 4,500 cents (€45) per point above, up to `maxMonthlyBudgetCents` €20,000. The daily outsourced milli-points = `floor(Σ_tiers dailySpendInTier · 1000 / centsPerPoint)`. Outsourcing costs more per point than a salaried developer (about €17 per point), the price of flexibility. Payment is skipped, and the points forfeited, on a day the company cannot afford it.

### 12.3 Obsolescence

Software ages. Each day the stock loses `obsolescenceMonthlyBp / 30` of its value: `loss = roundHE(stockMilli · dailyBp / 10000)` where `dailyBp = obsolescenceMonthlyBp · (10000 + obsolescenceEventBp) / (30 · 10000)` (1.5% per month, tunable), computed with a milli carry. A company must keep developing to hold its quality; a product at steady state with `d` points per day settles at `d / (daily loss rate)`.

### 12.4 Quality curve

Quality (0 to 1000) is a piecewise-linear function of the development-point stock `D` with diminishing returns: breakpoints `(D, quality)` = (0, 0), (300, 150), (800, 320), (1600, 500), (3200, 680), (6400, 830), (12800, 930), (25600, 990), (40000, 1000). Between points, `quality = q0 + floor((D − D0) · (q1 − q0) / (D1 − D0))` with `D` in whole points (milli rounded down); beyond the last point quality is 1000. Slopes strictly decrease (a test enforces it). The founder alone reaches the launch threshold (150) in about 2 months and quality 500 in about 10 months (obsolescence slows it); each additional developer adds about 300 points per month.

### 12.5 Segment expectation

A segment expects quality `qualityExpectationPoints` (freelancers 450, small businesses 600, medium businesses 750) plus `qualityExpectationDriftPerMonth` per elapsed month (4, 3, 3), scaled by `(10000 + qualityExpectationEventBp) / 10000`. The gap `quality − expectation` drives attraction (13.3) and churn (13.7).

## 13. Market model

Data: `data/industries/saas.json`. One shared market per season; every live product that targets a segment competes in it, whoever owns it. Market share and every market figure are computed by the simulation only.

### 13.1 Segments

| Segment | Potential customers | Reference price / month | Price sensitivity (milli) | Quality expectation | Base conversion | Monthly prospects (share of unserved pool) | Monthly churn | Payment | Sales |
|---|---|---|---|---|---|---|---|---|---|
| freelancers | 120,000 | €19 | 2,500 | 450 | 25% | 0.80% | 6.0% | card, immediate, 2.9% fee | none |
| small_business | 30,000 | €79 | 1,800 | 600 | 15% | 1.00% | 3.0% | 60% card, 40% invoice net 30 | helps |
| medium_business | 4,000 | €490 | 1,100 | 750 | 8% | 4.00% | 1.2% | invoice net 45 | required |

All values are (tunable). Hosting cost per active customer per month: €0.60, €2.50, €18.00. Bad debt on invoices: 0%, 1.5%, 0.8%.

### 13.2 Prospect flow

At every tick, for each segment `s`, the pool of unserved potential customers is `pool_s = max(0, potential_s · (10000 + marketSizeEventBp_s) / 10000 − Σ_p active(p,s))`. The number of prospects who actively shop this tick, in milli-customers, is

`F_s = roundHE(pool_s · 1000 · monthlyProspectBp_s · (10000 + demandEventBp_s) / (10000 · 10000 · 720))`.

Every prospect evaluates the live products that target the segment (13.3). A prospect only buys a product it knows about, so awareness (14) gates the flow. `leads` reported to players are `F_s · awareness / 10000` per product: the prospects who both shop and are aware of that product.

### 13.3 Attraction: multinomial logit with an outside option

For each live product `p` targeting segment `s`, the utility is

`U_p = −(sens_s · (10000 + priceSensEventBp_s) / 10000 / 1000) · ln(price_p / refPrice_s) + (qualitySlopeMilli_s / 1000) · (quality_p − expectation_s) / 100 + firstMover_p + sales_p`

- `firstMover_p = firstMoverUtilityMilli / 1000 · max(0, 1 − daysSinceFirstLaunch / firstMoverDurationDays)` for the product that was the first to go live in that segment, otherwise 0 (300 milli over 180 days, tunable; innovation is rewarded but the lead fades).
- `sales_p = ln(closeRate_c / 10000)` in segments with a sales requirement (`helps` or `required`), where `closeRate_c` is the company's close-rate multiplier (15.3); 0 in self-serve segments.

The attraction weight of product `p` is `w_p = (awareness_p,s / 10000) · exp(U_p)`; the outside option (buying nothing) has `w_0 = (10000 − baseConversionBp_s) / baseConversionBp_s`. Choice probability:

`P_p = w_p / (w_0 + Σ_j w_j)`, quantized to ppm: `Pppm_p = floor(P_p · 1,000,000)`.

Calibration identity: a fully aware prospect facing a single product with `U = 0` buys with probability exactly `baseConversionBp / 10000`. The outside option absorbs prospects who are unaware, unconvinced or priced out; raising a competitor's attraction lowers everyone else's share. Awareness enters through the weight, so well-known products draw more of the flow.

### 13.4 Conversion

New customers of product `p` this tick, in milli-customers, before sales coverage: `n_p = roundHE(F_s · Pppm_p / 1,000,000)`. After sales coverage (15.2) the effective value is `n'_p = roundHE(n_p · eff_p,s / 10000)`. The effective milli-customers are added to the product-segment carry (`leadsMilli`); `floor(carry / 1000)` whole customers join `activeCustomers` and the remainder stays. A segment cannot gain more customers than its remaining pool.

### 13.5 Word of mouth

Satisfied customers talk. Word of mouth raises awareness (14.3), never customers directly, so it is bounded by the same logit.

### 13.6 Market share

`customerShare(c,s) = active(c,s) / Σ_c' active(c',s)` and `mrrShare(c,s) = MRR(c,s) / Σ_c' MRR(c',s)`, both in bp. Overall share is `Σ_s MRR(c,s) / Σ_s Σ_c' MRR(c',s)`. Rankings use the MRR-weighted share.

### 13.7 Churn

Daily, per product and segment: monthly churn in bp is

`churnBp = clamp(baseChurnBp_s · (10000 − churnQualitySensitivityBp_s · (quality − expectation) / 100) / 10000 · (10000 + churnEventBp_s) / 10000, floor, cap)`

with `floor = baseChurnBp_s · 4000 / 10000` and `cap = baseChurnBp_s · 20000 / 10000`. The daily hazard in ppm is `dailyPpm = round(1,000,000 · (1 − (1 − churnBp / 10000)^(1/30)))` (float, quantized). Churned milli-customers `= active · 1000 · dailyPpm / 1,000,000` are added to `churnCarryMilli`; whole customers leave. Better products retain customers longer (about 10% less churn per 100 quality points above expectation for freelancers, 15% for medium businesses); a product below expectation loses customers faster, up to 2× the base.

### 13.8 Market growth and drift (monthly)

`potential_s` grows monthly by `roundHE(potentialGrowthAnnualBp_s / 12)` bp compounded (6%, 4%, 3% per year, tunable). The quality expectation drifts up by `qualityExpectationDriftPerMonth` points.

## 14. Marketing

### 14.1 Budget and spend

`SET_MARKETING_BUDGET {productId, dailyBudgetCents, segmentWeightsBp}` sets a daily budget (maximum `marketing.maxDailyBudgetCents` = €5,000) and weights over the product's target segments (bp, summing to 10,000). Hourly, spend for the hour is `floor(daily · h' / 24) − floor(daily · (h'−1) / 24)` with `h'` the hour of the day (1-based), so 24 hours sum exactly to the daily budget. It is posted as `MARKETING_SPEND` if the company can afford it; otherwise the hour is skipped. Spend is split across segments by weight using the largest-remainder method. Marketing may run on an `in_development` product (pre-launch buzz); awareness decays like any other.

### 14.2 Awareness stock

Each product and segment has an awareness stock `a` in bp (0 to 10,000). Daily:

`spendEff = S_day · (10000 + marketingEfficiencyBp) / 10000` where `S_day` is the spend actually paid over the last 24 hours in that segment and `marketingEfficiencyBp` comes from marketing specialists (16.3) and events;

`gainBp = roundHE(maxDailyGainBp_s · spendEff / (spendEff + halfSaturationDailySpendCents_s))` — **diminishing returns**: the more is spent, the smaller the extra gain, saturating at `maxDailyGainBp` (600 bp);

`womBp` is the word-of-mouth push of existing customers (14.3);

`a' = clamp(a − roundHE(a · decayDailyBp_s / 10000) + roundHE((10000 − a) · (gainBp + womBp) / 10000), 0, 10000)`.

The factor `(10000 − a)` means a well-known product gains less from the same spend. Decay is 3.0%, 2.0% and 1.2% per day for freelancers, small and medium businesses (brand memory lasts longer in business markets). At freelancer parameters (ignoring word of mouth), €30 per day sustains roughly 21% awareness, €100 per day about 40% and €300 per day about 55% (tunable): tripling spend from €100 to €300 adds about 15 points.

### 14.3 Word of mouth

`womBp` in 14.2 is the per-day awareness push from existing customers: `active · wordOfMouthMilliBpPerCustomer / 1000` bp scaled by a satisfaction factor `(5000 + 10 · quality) / 10000` (0.5 at quality 0, 1.5 at quality 1000) and capped at `wordOfMouthCapBp`:

`womBp = min(wordOfMouthCapBp, floor(active · wordOfMouthMilliBpPerCustomer · (5000 + 10 · quality) / (1000 · 10000)))`.

## 15. B2B sales capacity

### 15.1 Capacity

Segments with `sales.requirement` of `helps` or `required` need sales capacity. A company's monthly lead capacity in segment `s` is `capacity_s = roundHE(Σ_m leadsPerManagerMonthly_s · productivityBp_m / 10000) + founderSalesLeadsPerMonth` where `m` ranges over its sales managers and the founder contributes 8 leads per month (tunable, so a solo founder can sell a few medium deals slowly). Capacity is shared by all of the company's products in the segment.

### 15.2 Coverage

Per hour, the leads in a sales-driven segment are `L_s = Σ_p F_s · awareness_p / 10000` (milli). Hourly capacity is `capacity_s · 1000 / 720`. Coverage `cov_s = min(10000, roundHE(capacityMilliPerHour · 10000 / L_s))` (10,000 when `L_s = 0`). The efficiency applied in 13.4 is

`eff = cov + roundHE((10000 − cov) · unassistedConversionBp_s / 10000)`

so `required` segments (unassisted 0) convert only the covered share, `helps` segments keep 60% of conversion for unhandled leads, and self-serve segments always keep 100%. A medium business without any sales capacity converts nothing; the founder's 8 leads per month cover little. Capacity is not stored: it is recomputed every tick.

### 15.3 Close rate

`closeRate_c = closeRateBaseBp + roundHE(closeRateProductivityShareBp · avgProductivityBp / 10000)` with 7,000 and 3,000 (role `sales_manager`), `avgProductivityBp` being the capacity-weighted average of the company's sales managers (8,300 when none, the founder's reference). A reference manager gives about 9,490 bp; a top manager about 11,400 bp. It enters the logit as `ln(closeRate / 10000)` (15.2 handles volume, this handles quality of conversion).

## 16. Employees

Data: `data/employees/roles.json`, `candidate_generation.json`, `names.json`, and the `hiring`, `productivity` and `motivation` sections of `shared/rules/economy.json`.

### 16.1 Roles and salary ranges

| Role | Monthly gross salary range | Main output |
|---|---|---|
| developer | €2,800 – €6,500 | development points (12.2) |
| sales_manager | €2,500 – €6,000 | lead capacity and close rate (15) |
| marketing_specialist | €2,400 – €5,500 | marketing efficiency (16.3) |

An employee has `{id, companyId, roleId, name, salaryMonthlyCents, experienceYears, skill 0–100, motivation 0–100, hiredTick}`. A company may employ at most `maxEmployeesPerCompany` (25).

### 16.2 Productivity

`productivityBp = roundHE(skillBp · expBp · motivBp / 10^8)` where

- `skillBp = 6000 + 80 · skill` (skill 0 → 60%, skill 100 → 140%);
- `expBp = 9000 + 150 · min(experienceYears, 10)` (0 years → 90%, 10+ years → 105%);
- `motivBp = 5000 + 50 · motivation` (motivation 0 → 50%, 100 → 100%).

Example: skill 50, 5 years, motivation 70 gives `10000 · 9750 · 8500 / 10^8 = 8,288` bp. Skill and motivation matter most; experience is a modest bonus.

### 16.3 Marketing efficiency

`marketingEfficiencyBp = roundHE(maxBoostBp · S / (S + halfBoostProductivityBp)) + eventBp` with `S = Σ productivityBp` of the company's marketing specialists, `maxBoostBp = 10000` and `halfBoostProductivityBp = 15000`. One reference specialist gives about 3,560 bp (+35.6% effective spend), two about 5,250, three about 6,240: diminishing returns.

### 16.4 Payroll costs and market rate

Employer payroll costs = **30%** of gross salary (6100). Recruitment fee = **1 month** of gross salary (6300), severance = **1 month** of gross salary (6800), software and tools = **€80** per employee per month (6500). The market rate of a person is `marketRate(skill, exp) = min + roundHE((max − min) · (6000 · skill / 100 + 4000 · min(exp, 15) / 15) / 10000)` for the role's salary range, times `(10000 + salaryMarketEventBp) / 10000`.

### 16.5 Motivation

Motivation is an integer 0 to 100, updated daily. The daily target is

`target = clamp(baseline + salaryEffect + momentum + workload − insolvent − overdue, 0, 100)`

- `baseline` = 60;
- `salaryEffect = clamp(floor((salary · 10000 / marketRate − 10000) / 50), −30, +20)`: paid 10% under market is −20, paid 10% over is +20;
- `momentum` = +8 when the company's 30-day smoothed MRR grew by at least 500 bp, −8 when it fell by at least 500 bp, else 0;
- `workload = −min(15, 5 · max(0, nonRetiredProducts / employeesInRole − 1))` computed with integer division (more products per person than 1 costs motivation);
- `insolvent` = 10 while the company is insolvent, 0 otherwise;
- `overdue` = 10 while any payroll balance is overdue.

Motivation moves toward the target by `step = roundHE(diff · 1500 / 10000)`, at least 1 in absolute value when `diff ≠ 0`. A **missed payroll** (payment run that could not pay the whole accrued balance) immediately lowers every employee's motivation by `missedPayrollImmediateHit` (25). An employee whose motivation stays below `quitThreshold` (15) for `quitAfterDays` (14) consecutive days resigns: no severance; accrued salary stays owed. New hires start at motivation `initial` (70).

### 16.6 Shared candidate market

One candidate pool per season, shared by all companies, per role. A candidate is `{id, roleId, name, skill, experienceYears, askingSalaryMonthlyCents, availableUntilTick}`.

- **Daily refresh (hour 0):** remove expired candidates; add new candidates up to `poolSize` (30 developers, 20 sales managers, 20 marketing specialists), at most `newCandidatesPerDayMax` per role per day (3, 2, 2), from the `pool:<roleId>` RNG stream. Availability lasts 14 to 45 days (uniform).
- **Generation:** skill = `clamp(roundHE(skillMean + skillStdDev · z), 10, 95)` where `z` is the standardized sum of four uniform integer draws (Irwin–Hall n = 4); experience = `clamp(roundHE((skill − 30) / 8) + u, 0, 20)` with `u` uniform in [−2, +2]; name = a random first and last name from `names.json` (no repeats among pool members).
- **Asking salary:** `ask = roundTo(marketRateRaw · (10000 + noise) / 10000, 1000)` where `marketRateRaw` is the 16.4 formula without the event factor and `noise` is uniform in [−1000, +1000] bp, rounded to a multiple of €10; events then scale it by `(10000 + salaryMarketEventBp) / 10000`.
- **Offers:** `HIRE_CANDIDATE {candidateId, offeredSalaryMonthlyCents}` is accepted as a pending offer immediately if the offer is within 50% to 200% of the asking salary, the company has capacity and enough cash for the recruitment fee. All pending offers on a candidate are resolved at the next hourly step: each offer's *effective offer* is `offered · (10000 + appealBp) / 10000`; the candidate accepts the highest effective offer that is at least `reservation = ask · (10000 − reservationDiscountBp) / 10000` (discount 1,000 bp); ties go to the lowest command sequence. Losers are rejected with `CANDIDATE_TAKEN`; if no offer reaches the reservation all are rejected with `OFFER_TOO_LOW`. On acceptance the recruitment fee is posted, the employee starts and the candidate leaves the pool.
- **Company appeal** `appealBp = clamp(200 · [live product] + 300 · [30-day MRR growth ≥ 1000 bp] − 500 · [missed payroll in the last 30 days] − 1000 · [insolvent], −1500, +500)`: healthy, growing companies recruit more cheaply; distressed ones must overpay.

### 16.7 Firing

`FIRE_EMPLOYEE {employeeId}` posts `SEVERANCE` (1 month of gross salary, cash) and removes the employee from the next hourly step. It is rejected if the company cannot pay the severance. Accrued but unpaid salary stays in 2100 and is paid at the next payroll run.

### 16.8 Payroll accrual

Daily, for each employee on payroll, with monthly gross `M` and day `k` of the month (1 to 30) of the days employed: gross share `g = floor(M · k / 30) − floor(M · (k−1) / 30)`, employer cost `e = floor(E · k / 30) − floor(E · (k−1) / 30)` with `E = roundHE(M · 3000 / 10000)`. One `PAYROLL_ACCRUAL` per company per day: Dr 6000 `Σ g`, Dr 6100 `Σ e` / Cr 2100 `Σ (g + e)`. Employees hired or removed mid-month are paid exactly for the days employed; a salary change applies to the amounts accrued from the day of the change.

### 16.9 Hiring offers with competition (implemented, round 2)

The v1 engine resolves hiring once per game day, not per hour, and replaces the instant `HIRE_CANDIDATE` of the first
build with a pending offer (data: `server/src/simulation/season/rules.ts`, `hiring.ts`, `commands-hiring.ts`).

- `MAKE_HIRE_OFFER {candidateId, salaryCents}`: the salary must be within the role's allowed range (80% of the market
  minimum to 150% of the market maximum, the same band as `SET_EMPLOYEE_SALARY`); the candidate must still be in the pool
  and must not leave before the answer; the company needs room in the team counting its pending offers, at most 5 offers
  may wait at once, one per candidate, and the company needs cash for the recruitment fee (one month of the offered
  salary) when it makes the offer and again when the candidate answers.
- The offer is pending for `offerResolutionDays` = 3 game days (`resolvesDay = createdDay + 3`). It can be withdrawn for
  free with `WITHDRAW_HIRE_OFFER {offerId}` while pending.
- **Resolution** (daily tick, before the candidate pool refresh): for each candidate, every pending offer that is due
  that day (any company, human or AI) is ranked by `effective = floor(salary * (10000 + appealBp) / 10000)`, highest
  first, ties to the earlier offer. Offers below `reservation = floor(askingSalary * 9000 / 10000)` are never accepted.
  The best eligible offer wins (the company must still be active, have room in the team and the cash for the fee, else
  its offer lapses and the next one is tried). The winner is hired at the offered salary with motivation 70 and pays
  the recruitment fee; all other due offers are rejected. An offer that is still pending when its candidate is gone is
  marked `expired`.
- **Company appeal** `appealBp = clamp(200 [a live product] + 300 [MRR up at least 10% over the last completed month]
  - 500 [payroll overdue or last month missed] - 1000 [overdue for 30 days or more], -1500, +500)`: the same inputs as
  16.6, computed from the completed-month history.
- Notifications: `hire_accepted` for the winner; `hire_rejected` for the others (the message never names a salary);
  `hire_expired` when the candidate left. The view lists `candidates[i].competingOffers` (pending offers from other
  companies, a count only) and `company.hireOffers`.
- `HIRE_CANDIDATE {candidateId}` is **deprecated**: it makes the same offer at the asking salary. AI companies use
  `MAKE_HIRE_OFFER` with a salary of `ask * (1 + (hiringAggressiveness - 50) / 500)` rounded to EUR 10 (about +6% for the
  growth hacker, -5% for the financial manager), one offer at a time.

## 17. Operating costs

### 17.1 Hosting (cost of revenue)

Daily accrual per company: `roundHE(Σ_s active(s) · hostingCostPerCustomerMonthlyCents_s · (10000 + hostingEventBp_s) / (10000 · 30))` to 5000 / 2000 (section 10.4 for payment). €0.60, €2.50 and €18 per active customer per month.

### 17.2 Software and tools

Monthly at the month boundary: `roundHE(8000 · employeeDays / 30)` summed over employees (`employeeDays` = days employed in the month just ended), posted as `SOFTWARE_TOOLS` and paid in cash. The founder is not counted. If cash is short the amount is carried (in company state) and posted when it can be paid.

### 17.3 Office and other

The home office has no rent in the MVP (`homeOfficeRentMonthlyCents` = 0). The incorporation fee goes to 6900. There are no other fixed costs: nothing is charged that a player cannot see and influence.

## 18. Financing

Data: `data/investors/archetypes.json` and the `financing` section of `shared/rules/economy.json`.

### 18.1 Requests

`REQUEST_FINANCING {kind: equity|loan, amountCents}` creates a request. A company may have one open request and at most `maxOpenOffersPerCompany` (3) open offers; after a request there is a `requestCooldownDays` (30) cooldown. Requests are evaluated at the next daily process (hour 0). Results are zero or more offers; the player decides with `ACCEPT_OFFER` or `DECLINE_OFFER`. An offer is `{id, companyId, archetypeId, amountCents, preMoneyValuationCents, expiresTick, status open|accepted|declined|expired}` and is valid `offerValidityDays` (14) days. Accepting an expired offer is rejected with `OFFER_EXPIRED`.

### 18.2 Investor evaluation

For a request of `amount`, each archetype with `amountMinCents ≤ amount ≤ amountMaxCents` is evaluated:

1. **Hard requirements** (archetype `requirements`): live product; `minMrrCents` (smoothed MRR); `minMrrGrowthBp` (annualised six-month growth, 19.2); `maxMonthlyChurnBp`; `minGrossMarginBp` (trailing 3 completed months). A null limit is not required.
2. **Criteria score** `Σ weightBp · score(metric, floor, ceiling) / 10000` over seven criteria: MRR, MRR growth, churn, gross margin, team size (non-founder employees), market share, runway. The score is 0 to 10,000 bp and must reach `minScoreBp`.
3. **Pricing:** `pre = equityValue · (10000 − preMoneyDiscountBp) / 10000 · (10000 + investorAppetiteEventBp) / 10000`, never above the model equity value (19.4). The offered amount is `min(amount, floor(pre · maxStakeBp / (10000 − maxStakeBp)))`; if it falls below `amountMinCents` there is no offer.

Archetypes (tunable):

| Archetype | Cheque | Needs | Discount | Max stake | Min score |
|---|---|---|---|---|---|
| business_angel | €25,000 – €150,000 | a live product | 20% | 40% | 35% |
| seed_fund | €250,000 – €1,500,000 | MRR ≥ €5,000, growth ≥ 30%/yr, churn ≤ 8%, gross margin ≥ 50% | 25% | 30% | 45% |
| growth_fund | €2,000,000 – €10,000,000 | MRR ≥ €50,000, growth ≥ 20%/yr, churn ≤ 4%, gross margin ≥ 60% | 15% | 25% | 55% |

### 18.3 Equity rounds

`ACCEPT_OFFER` for an equity offer re-checks the offer (not expired, company not bankrupt), issues `N` new shares to the investor holder (11.2), posts `EQUITY_ROUND` (Dr 1000 / Cr 3000) and records the round price. Founder ownership falls by dilution only; no cash goes to the founder personally.

### 18.4 Bank loans

Requirements: at least `minRevenueMonths` (3) completed months of revenue; `amount ≤ maxMultipleOfMonthlyRevenue` (6) × average monthly revenue of the last 3 completed months; `amount ≥ minAmountCents` (€1,000); at most `maxOpenLoansPerCompany` (1) loan; company active.

- **Risk score** = weighted `score()` of runway, gross margin, churn, MRR growth and payroll reliability (weights 35%, 20%, 20%, 15%, 10%).
- **Rate** `rateBp = clamp(baseRateBp + roundHE(maxRiskSpreadBp · (10000 − riskScore) / 10000) + loanRateEventBp, minRateBp, maxRateBp)` with base 600, spread up to 800, bounds 600 and 1,400 (6% to 14%).
- **Term** from `amount / averageMonthlyRevenue`: up to 2× → 12 months, up to 4× → 24, up to 6× → 36.
- **Drawdown:** `ACCEPT_OFFER` posts `LOAN_DRAWDOWN` (Dr 1000 / Cr 2500).
- **Amortization:** monthly rate `r = rateBp / 120000`. The level installment is

  `PMT = roundHE(P · r / (1 − (1 + r)^(−n)))`

  computed in fixed-point BigInt arithmetic (scale 10^12, repeated squaring, round half even at each multiplication) so it is identical on every machine. Each month boundary: `interest = roundHE(outstanding · rateBp / 120000)` (`INTEREST_EXPENSE`), `principal = PMT − interest` (`LOAN_REPAYMENT`); the final installment pays `outstanding + interest`. Interest is paid in cash when due (no accrued interest account). If cash is short, interest is paid first, then principal, each capped at cash; the unpaid remainder is overdue (21). There is no penalty interest in the MVP.

### 18.5 Offer expiry

Offer status flips to `expired` at the month boundary after `expiresTick`; acceptance is validated against `expiresTick` regardless.

## 19. Valuation

### 19.1 Inputs

`MRR` is the 30-day smoothed MRR; `ARR = 12 · MRR`. Gross margin and operating margin are over the trailing 6 completed months (`marginWindowMonths`); churn is the customer-weighted average monthly churn of the last 30 days; growth as in 19.2.

### 19.2 Growth

Annualised six-month growth in bp: `growthBp = roundHE(MRR_now² · 10000 / MRR_past²) − 10000`, with `MRR_past` the smoothed MRR six months earlier (BigInt, exact; the square annualises a six-month ratio). If `MRR_past` is 0, growth is the maximum `growthTermMaxMilli · growthDivisor` when `MRR_now > 0`, else 0. Growth is capped at 50,000 bp.

### 19.3 Multiple

`multipleMilli = clamp(3000 + growthTerm + churnTerm + grossMarginTerm + operatingMarginTerm, 1000, 12000)` (1.0× to 12.0×), where

- `growthTerm = clamp(floor(growthBp / 5), −1000, +5000)`;
- `churnTerm = clamp((300 − monthlyChurnBp) · 5, −2000, +1500)`;
- `grossMarginTerm = clamp(floor((grossMarginBp − 7000) / 4), −1000, +1000)`;
- `operatingMarginTerm = clamp(floor(operatingMarginBp / 10), −1500, +1500)`.

### 19.4 Enterprise and equity value

- `EV = roundHE(ARR · multipleMilli / 1000)`, with a replacement-cost floor of `liveProductDevelopmentPoints · 1200` cents when at least one product is live (1200 cents per point is below the in-house cost of a point, so developing only to raise the floor never pays).
- Debt = Loans payable (2500). Net other liabilities = 2000 + 2100 + 2200 balances; AR counts as an asset.
- `equityValue = max(0, EV + Cash + AR − Debt − AP − AccruedPayroll − TaxPayable)`.
- Net tangible assets `NTA = Cash + AR − all liabilities`; `equityValue` is never below `max(0, NTA)` (this only matters when `EV = 0`).
- **Founder stake value** = `roundHE(founderShares · equityValue / sharesOutstanding)`.

Valuation is informational: it prices investor offers, feeds rankings and appears on dashboards. It never moves cash. A bankrupt company has equity value 0.

## 20. Income tax

- Rate `incomeTaxRateBp` = **25%** on positive annual profit; losses carry forward without time limit and offset up to 100% (`carryForwardOffsetLimitBp`) of later taxable profit.
- **Accrual (yearly).** At each year boundary (year 2 is accrued at `endTick`, which is a year boundary), per company: `pretax = Σ (operating profit + other income − interest)` since the later of the company's founding and the previous year boundary. If `pretax ≤ 0`, `lossCarryForward += −pretax`. Otherwise `taxable = max(0, pretax − min(lossCarryForward, pretax · limitBp / 10000))`, the used part is deducted from the carry-forward, and `tax = roundHE(taxable · 2500 / 10000)`. `INCOME_TAX_ACCRUAL` (Dr 8000 / Cr 2200) is posted for `tax > 0`.
- **Payment.** `paymentDelayDays` (30) after the accrual: at the first month boundary on or after `accrualTick + 720`, `INCOME_TAX_PAYMENT` (Dr 2200 / Cr 1000), capped at cash; an unpaid remainder is overdue (21). Year 1 tax is paid at tick 9,360; the year-2 tax is accrued at `endTick` and shown as a liability.
- Company stores `lossCarryForwardCents` in its state (not in the ledger).
- Persons pay no tax in the MVP.

## 21. Insolvency and bankruptcy

- **Payments are capped at cash.** A liability payment (payroll, AP, loan installment, tax) pays `min(balance, availableCash)` in priority order payroll → loan → AP → tax. The unpaid remainder is *overdue* with `dueTick` equal to the scheduled payment tick. Overdue balances are retried at every daily process while cash is above zero.
- **Missed payroll.** A payroll run that could not pay the whole accrued balance is a missed payroll (16.5).
- **Obligation age** = days since the `dueTick` of the oldest unpaid overdue balance. At age ≥ **30 days** (`insolvencyDays`) the company becomes `insolvent`; at age ≥ **60 days** (`bankruptcyDays`) it becomes `bankrupt`. Paying all overdue balances returns an insolvent company to `active`; bankruptcy is final.
- **Implementation (v1, round 2):** payroll at the monthly close pays `min(owed, cash)`; whatever remains stays in 2100
  and the company is flagged overdue (`payrollOverdueSinceDay`, the 60-day clock). Every day the cash on hand is applied
  to the arrears; when they are cleared the clock stops (and a `Payroll arrears cleared` notification is sent). A missed
  loan instalment starts the same clock and it stops at the next close where everything is paid. Notifications:
  `payroll_missed` and `loan_missed` (critical), `low_runway` (runway under 3 months, critical under 1.5, at most every
  30 days), `insolvency_warning` (overdue 30 days or more, every 15 days), `bankruptcy`.
- **Insolvent restrictions:** cannot hire, launch products, raise equity or loans, or top up with new shares priced above the last round; may still sell, pay and fire. Candidate appeal and employee motivation drop (16.5, 16.6).
- **Bankrupt:** all products retire, customers lapse at the next daily process, payments stop, the company is frozen and ranks below every solvent company (23). The founder keeps remaining personal cash. The season-level restart rule (default: one restart with remaining personal cash, ranked below solvent companies) is specified in the game design document and the seasons module.

## 22. Dynamic events

Data: `data/events/events.json` (16 templates), `events` section of `shared/rules/economy.json`.

### 22.1 Catalog summary

| Id | Category | Scope | Effects | Duration (days) | Cooldown |
|---|---|---|---|---|---|
| `sector_demand_surge` | demand | random segment | segment demand +20% | 20–45 | 60 |
| `cloud_price_increase` | costs | global | hosting cost +15% | 60–120 | 180 |
| `ai_tooling_breakthrough` | technology | global | quality expectation +8%, obsolescence +20% | 90–150 | 270 |
| `economic_downturn` | economy | global | demand −18%, price sensitivity +15%, bad debt +40% | 60–120 | 240 |
| `economic_recovery` | economy | global | demand +12% | 45–90 | 240 |
| `new_market_opportunity` | opportunity | random segment | market size +15% | 90–180 | 150 |
| `data_protection_rules` | regulation | global | hosting cost +8%, marketing efficiency −5% | 120–240 | 360 |
| `remote_work_boom` | consumer | freelancers | demand +25%, price sensitivity −5% | 60–120 | 300 |
| `consumer_budget_tightening` | consumer | random segment | price sensitivity +20%, churn +15% | 45–90 | 120 |
| `interest_rate_hike` | interest_rates | global | loan rate +2.00 points, investor appetite −10% | 90–180 | 180 |
| `interest_rate_cut` | interest_rates | global | loan rate −1.50 points, investor appetite +8% | 90–180 | 180 |
| `tech_talent_shortage` | costs | global | salary market +12% | 90–180 | 240 |
| `key_client_exodus` | consumer | random segment | 18% of the segment's customers leave at once, churn +25% | 30–60 | 150 |
| `payment_processor_hold` | economy | global | card payouts held 20 days | 15–30 | 200 |
| `datacenter_outage` | costs | global | emergency bill of 14% of MRR, churn +15% | 20–35 | 180 |
| `late_paying_clients` | economy | random segment | invoices collected 40 days late, bad debt +50% | 45–90 | 210 |

### 22.2 Effect targets

`deltaBp` is a relative change in bp, except `loan_rate` (absolute change of the annual rate in bp), `collection_delay` and `payout_hold` (absolute days times 100).

| Target | Scope | Applied to |
|---|---|---|
| `segment_demand` | segment | `demandEventBp` in prospect flow (13.2) |
| `market_size` | segment | `marketSizeEventBp` in pool size (13.2) |
| `price_sensitivity` | segment | `priceSensEventBp` in utility (13.3) |
| `quality_expectation` | segment | `qualityExpectationEventBp` (12.5) |
| `churn` | segment | `churnEventBp` (13.7) |
| `hosting_cost` | segment | `hostingEventBp` (17.1) |
| `bad_debt` | segment | `badDebtBp` of invoices (10.2) |
| `salary_market` | global | candidate asking salary and market rate (16.4, 16.6) |
| `marketing_efficiency` | global | `marketingEfficiencyBp` (16.3) |
| `obsolescence` | global | obsolescence rate (12.3) |
| `loan_rate` | global | loan rate (18.4) |
| `investor_appetite` | global | investor pre-money (18.2) |
| `customer_loss` | segment | one-time share of the segment's customers lost when the event starts (22.4) |
| `incident_cost` | global | one-time emergency bill, share of each company's MRR (22.4) |
| `collection_delay` | segment | days (`deltaBp` / 100) added to the due day of invoices created while active (22.4) |
| `payout_hold` | global | days (`deltaBp` / 100) before card payouts reach the bank (22.4) |

Effects of all active events on one target add up and are clamped to `[modifierMinBp, modifierMaxBp]` (−80% to +200%); a `global` event with a segment-capable target applies to all segments; a `random_segment` or fixed-segment event may only carry segment-capable targets (a test enforces this).

### 22.3 Triggering and coherence rules

- Events are **season-level**: everyone in the season experiences the same events. They are drawn from the `events` RNG stream so replays are exact.
- At each day boundary: expire events whose end tick passed (their cooldown starts), then, if fewer than `maxConcurrentEvents` (2) are active and at least `minGapDays` (7) passed since the last trigger, trigger with probability `dailyTriggerChanceBp` (3% per day, so about one event per month).
- The candidate set is the templates that are off cooldown and whose **preconditions hold on the current state**. Metrics: `elapsedDays`; `activeEventCount`; `demandModifierBp` (mean current demand modifier across segments); `loanRateDeltaBp` (sum of active loan-rate effects); `segmentPenetrationBp` (active customers / potential in the event's target segment, chosen first for `random_segment`).
- One candidate is picked by `weight`; duration is uniform in `durationDays`.
- Coherence examples: a recovery can only follow a downturn (demand modifier at most −500 bp); a downturn needs at most one other active event and no existing demand slump; a hike needs the current loan-rate delta at or below zero and a cut needs it at or above zero, so rate events partly offset instead of piling up; new market opportunities need a segment under 30% penetration; technology and regulation events never occur in the first months.
- Events never delete value: they scale rates and prices through the formulas above and are logged in `events_log` with their effects, so results stay explainable.

### 22.4 Cash shocks (round 3)

Four templates exist to make a cash crunch a normal part of a season rather than a rare accident (28.1 wants one in 60 to
100% of seasons). They are season-level like every event, so every company sees the same shock and the outcome depends on
how thin its cash is:

- **Key clients leave** (`customer_loss`): when the event starts, `floor(customers x deltaBp / 10000)` customers of the
  event's segment leave each live product at once (they return to the prospect pool), on top of the churn effect.
- **Datacenter outage** (`incident_cost`): when the event starts every active company with a live product is billed
  `floor(MRR x deltaBp / 10000)` for emergency capacity and credits: `HOSTING_ACCRUAL` (Dr 5000 / Cr 2000) and, if cash
  allows, an immediate `AP_PAYMENT`; otherwise the bill waits in accounts payable.
- **Payment processor review** (`payout_hold`): at a monthly close inside the event, the card share of the month is booked
  as revenue but lands in receivables (net of the card fee) with a due day `day + deltaBp / 100`; it is collected at the
  first close on or after that day. Payroll is due at the same close, so a company with less than one payroll in the bank
  misses it for one month.
- **Clients pay late** (`collection_delay`): invoices created at a close inside the event are due `deltaBp / 100` days
  later than the segment's invoice term; card payments are unaffected.

Collections happen at the monthly close, so a 45 day delay really costs two months. The 60 day bankruptcy clock (21)
starts at the first missed payroll; a company that clears its arrears at the next close never gets near it.

## 23. Rankings

Data: `shared/rules/ranking.json`. Server-validated figures only.

### 23.1 Metrics

Computed per company at each daily snapshot:

1. **Founder stake value** (cents) — 19.4.
2. **Profitability** — operating margin (bp) over the last `profitabilityWindowMonths` (6) completed months. If trailing revenue is below `minRevenueForMarginCents` (€1,000) the value is −10,000 bp.
3. **Growth** — annualised 6-month MRR growth (19.2) with the past MRR floored at `minMrrForGrowthCents` (€500): `growthBp = roundHE(MRR_now² · 10000 / max(MRR_past, 50000)²) − 10000`, capped at 50,000 bp; if current MRR is below the minimum the value is −10,000 bp.
4. **Market share** — MRR-weighted overall share (13.6).
5. **Stability** (0 to 10,000 bp) = `0.40 · min(runway, 12) / 12 · 10000 + 0.30 · payrollReliabilityBp + 0.30 · solvencyScoreBp`, where solvency is 10,000 active, 3,000 insolvent (`insolventSolvencyScoreBp`), 0 bankrupt.
6. **Sustainability** (0 to 10,000 bp) = `0.50 · churnScore + 0.50 · cashFlowScore`: `churnScore = clamp(5000 + 5000 · advantage / churnFullAdvantageBp, 0, 10000)` with `advantage = (segmentAverageChurn − companyChurn) · 10000 / segmentAverageChurn` (MRR-weighted across the company's segments; 0 without customers); `cashFlowScore = 10000 · (completed months in the last 6 with positive operating cash flow) / (completed months in the window)`, 0 when no month completed.

### 23.2 Overall score (0 to 1000)

`percentile_i = roundHE((2 · below + ties) · 1000 / (2 · (N − 1)))` where `below` counts other companies with a strictly worse value and `ties` counts other companies with an equal value (mid-rank); a one-company season scores 500. For the stability and sustainability components, "better" means higher. The daily overall score is `Σ weightBp · percentile / 10000` with weights **30% founder stake value, 20% profitability, 15% growth, 15% market share, 10% stability, 10% sustainability**.

### 23.3 Time averaging

The score of record is the arithmetic mean of the daily scores over the last `averagingWindowMonths` (3) game months (90 snapshots), or over all snapshots when fewer exist. The final ranking uses the mean at `endTick`. Averaging blunts end-of-season spikes.

### 23.4 Order and bankruptcy

Companies are ordered by (solvent before bankrupt, overall score descending, founder stake value descending, participant id ascending). Bankrupt companies rank below every solvent company whatever their score.

### 23.5 Secondary rankings

Five rankings by raw metric (higher is better), same tie-breakers, solvent before bankrupt: highest growth (annualised MRR growth), highest profitability (operating margin), largest market share, best innovation (`innovationIndex` = best live product quality (0–1000) + 100 per segment in which the company launched first, capped at +200), best financial management (the continuous score below). Secondary rankings use the same 3-month averaging.

**Implementation (v1, round 2).** The v1 engine computes the secondary entries from the latest values, with these
sliding windows of completed months, and returns "n/a" (`value: null`) instead of a degenerate number:

| Ranking | Window | n/a until | Display |
|---|---|---|---|
| highest growth | MRR of the latest completed month against the one up to 6 months earlier, annualised, capped at +500% and floored at -100% | 4 completed months of history and a starting MRR of at least EUR 500 | `+34.2%/yr` |
| highest profitability | operating margin over the last 6 completed months, clamped -200% to +100% | 3 completed months and EUR 1,000 of revenue in the window | `+12.5%` |
| largest market share | live share of recurring revenue | the company has no MRR | `19.0%` |
| best innovation | best live product quality + 100 per segment launched first (max +200) | no live product | `412 pts` |
| best financial management | continuous score 0 to 1000, below | 3 completed months | `612.4 pts` |

**Financial management score (round 3).** The v1 formula (payroll reliability + runway capped at 24 months + a net assets
flag) gave every company the same 1,680 points early in a season, so the ranking was a tie. It is now a sum of four
smooth terms with one decimal, `n/a` until three months have closed:

| Term | Points | Formula |
|---|---|---|
| Cash cushion | 0 to 350 | `350 * ln(1 + m) / ln(37)` with `m` = cash in months of monthly costs, capped at 36 |
| Operating margin | 0 to 250 | `250 * (clamp(margin, -50%, +50%) + 50%)`, margin over the last 6 completed months |
| Cost coverage | 0 to 200 | `200 * clamp(MRR / monthly costs, 0, 2) / 2` |
| Reliability | 0 to 200 | `150 *` share of recent months with payroll paid on time `+ 50 *` (no arrears now) `* (1 - debt load)`, debt load = loans outstanding / (cash + 6 x MRR) |

Over seeds the scores of the eight companies are distinct and spread over several hundred points (a test checks it).

`n/a` entries sort after every real value. The same `growthBp` and `operatingMarginBp` (nullable) feed the overall score:
a missing margin counts as -100% and a missing growth as 0%, so early in a season they neither reward nor punish. The
valuation multiple and investor checks keep their own 6-month growth figure (`momentumBp`), which is never displayed.

## 24. Anti-exploit rules

- **Debt never raises the score.** Cash from a loan is offset by the loan in equity value; the interest paid lowers profitability.
- **Dilution never raises the score.** Offers are priced at or below model equity value, so founder stake value cannot rise through a round (19.4, 11.2). The technology floor is below the real cost of developing the points it values.
- **Valuation uses smoothed inputs.** 30-day smoothed MRR, six-month growth and margins resist end-of-period spikes; scores are averaged over 3 months.
- **Minimum bases.** Growth earns nothing from tiny MRR (floored at €500); margins need €1,000 of trailing revenue.
- **MRR-weighted share.** Giving the product away at €1 does not buy market share; `minPriceCents` is €1 but share is measured in MRR.
- **Reverse exploits.** No ranking input can be changed by a command in the same tick without a cost in the ledger; all inputs come from the ledger and simulation state.
- **No leakage between entities.** Company cash cannot return to the person; there are no dividends in the MVP.
- **AI does not cheat.** AI companies see only what a human in the same seat could see and use the same commands and rates.
- **Rate limits** on commands and one financing request per 30 days stop request spam.
- **Founding fee and minimum contribution** stop zero-cost company churn.
- **Bankrupt ranks last** so that deliberate bankruptcy cannot be used to lock in a good intermediate score.

## 25. Command timing

Commands (human and AI) are validated and applied immediately between ticks in server arrival order, each stamped with `appliedAfterTick` and a season-wide sequence number. Monetary effects that belong to a command (contribution, fee, severance, equity round, loan drawdown) are posted at once with tick `appliedAfterTick`. Behavioural consequences (production, marketing, customers, hiring resolution) appear from the next tick. Replaying the logged commands at the same positions reproduces the season.

## 26. Determinism

RNG streams are named and seeded from the season seed: `pool:<roleId>` (candidates), `events`, `ai:<participantId>`. A stream's draws never depend on another stream. All ordering is by ascending id. No iteration over unordered collections affects results. Floats are used only as listed in section 2 and quantized immediately. Rounding is half to even everywhere.

## 27. Worked examples

**Opening.** A player founds a company with a €7,500 contribution: person cash €10,000 → €2,500; company cash €7,500 − €250 = €7,250; founder holds 1,000,000 shares.

**Equity round.** A business angel offers €50,000 at €150,000 pre-money: `N = roundHE(5,000,000 · 1,000,000 / 15,000,000) = 333,333` shares (price 15 cents per share); post-money €200,000; investor 25.0% (333,333 / 1,333,333), founder 75.0% (1,000,000 / 1,333,333).

**Loan.** €30,000 over 24 months at 10%: `r = 10 / 1200`, installment ≈ €1,384; first-month interest €250.00 and principal ≈ €1,134.

**Valuation.** MRR €40,000 (ARR €480,000), growth +100% per year (+2,000), churn 3% (0), gross margin 80% (+250), operating margin 10% (+100): multiple 5.35×, EV €2,568,000; with €50,000 cash and €30,000 of loans, equity value €2,588,000.

**Profitable but out of cash.** A company bills €20,000 a month, of which €15,000 to medium businesses on net 45: it books €20,000 of revenue but collects the invoices 60 days later, while payroll of €16,000 is due every month: operating profit is positive, cash is not.

## 28. Calibration targets and verification

### 28.1 Targets (design brief section 10)

- A competent player reaches **€20,000 – €60,000 MRR by game month 24**; top players can exceed **€150,000**.
- In a season of 8 companies **at least one typically meets a cash crunch** (cash below the next payroll).
- An **inactive company decays**: after a company stops acting, awareness decays to zero, the product ages and the segment expectation drifts up, customers churn and none replace them, so MRR trends to zero; if it still employs people, payroll drains its cash until it becomes insolvent.
- No company reaches more than 60% of any segment's potential customers; segment prices stay between 0.3× and 3× of reference.

### 28.2 Batch verification procedure

1. Run 200 test-preset seasons (`msPerTick` null, 17,280 ticks) with seeds 1 to 200 using scripted benchmark policies on the real command pipeline, never on private shortcuts: an **idle policy** (founds the company, launches a product, hires two employees, then stops acting), a **competent policy** (launch within month 3, price at reference, marketing at 12% of revenue, one developer per €5,000 MRR, one sales manager once medium business is targeted, loan when runway < 4 months) and a **top policy** (competent plus optimised marketing and sales mix).
2. Also run 200 seasons of 8 AI companies (all five profiles present).
3. Compute per seed: MRR at months 6, 12, 18, 24 per company; first-month cash crunch; bankruptcies; Gini of market share; funding rounds taken.
4. **Acceptance bands:** competent policy median MRR at month 24 in [€20,000, €60,000] and its 5th percentile above €5,000; top policy 95th percentile ≥ €150,000; idle policy: MRR at month 24 below 25% of its peak MRR, and insolvent or bankrupt in at least 90% of seeds; at least one cash crunch in 60% to 100% of AI seasons; at most 15% of AI companies bankrupt; each AI profile's median MRR within a factor 3 of the best profile's; no invariant violation (section 30) in any run.
5. If a band fails, adjust parameters in this order: `baseConversionBp`, `monthlyProspectBp`, `maxDailyGainBp`/`halfSaturationDailySpendCents`, hosting and salary levels. Each change updates this document, bumps no schema unless the structure changes, and is re-run with the same seeds. Changes to rules after a season begins are not allowed (the ruleset version is fixed per season).

### 28.3 Calibration of the v1 engine (round 2, 2026-11-22)

Tool: `npm run sim -- --seeds 1-100 --policy none|idle|competent|top [--tweak "freelancers.monthlyProspectBp*1.5,profile:innovator.pricingStanceBp=10800"]`
(seasons of 8 competitors: the scripted player of `tools/bot-policies.ts` as one human seat plus 7 AI, or 8 AI for `none`;
every action goes through `applyCommand`). `tests/seasons/calibration.test.ts` re-checks the bands on 8 seeds. The scripted
players are deliberately plain: **competent** launches in month 2, prices at reference, spends 12% of revenue on marketing
(a cash-based budget before revenue exists), adds one developer per EUR 5,000 MRR when the runway after the hire stays at
6 months or more, opens a small-business product from EUR 3,000 MRR and borrows only under 2.5 months of runway; **top**
prices 10% under reference, spends 45% of revenue on marketing, adds a developer per EUR 3,000 MRR and buys outsourced
development while cash allows; **idle** founds, launches, hires two developers and never acts again.

Changes (data first, one code fix): `data/industries/saas.json` freelancers `monthlyProspectBp` 80 to 120;
`pricingStanceBp` of the AI profiles growth hacker 8,500 to 9,000, aggressive competitor 8,000 to 8,500, innovator 11,500
to 10,800, financial manager 10,500 to 10,200. Code: payroll payments are capped at cash and retried daily (section 21)
instead of all-or-nothing, because a single missed month left companies bankrupt while holding more cash than the month's
payroll. Median MRR at the end of months 6, 12, 18 and 24 (100 seasons each; EUR):

| | before | after |
|---|---|---|
| AI growth hacker (n 200) | 3,584 / 15,440 / 30,768 / 47,096 | 4,905 / 21,726 / 40,673 / 59,126 |
| AI aggressive competitor (n 100) | 3,713 / 15,090 / 27,728 / 38,093 | 5,456 / 22,696 / 37,952 / 49,600 |
| AI strategic entrepreneur (n 100) | 1,425 / 5,434 / 10,393 / 17,832 | 2,024 / 8,332 / 17,537 / 30,144 |
| AI financial manager (n 200) | 1,220 / 4,740 / 8,420 / 13,040 | 2,290 / 9,396 / 18,468 / 26,876 |
| AI innovator (n 200) | 1,323 / 4,515 / 8,243 / 12,275 | 2,020 / 8,050 / 15,480 / 26,540 |
| best / weakest AI profile at month 24 | factor 3.8 | **factor 2.2** (target within 3) |
| **competent** player (n 100) | 4,370 / 8,702 / 12,980 / 16,822 | 6,413 / 14,218 / 20,795 / **26,895** |
| competent: 5th / 95th percentile at month 24 | 14,839 / 18,565 | **24,826** / 29,809 (target 5th above 5,000) |
| top player (n 100) | 5,398 / 11,857 / 17,315 / 22,101 | 8,679 / 20,877 / 30,139 / 37,078 |
| idle player | bankrupt 100%, MRR under 25% of peak in 100% | unchanged (target 90%) |
| AI companies bankrupt | 0 of 800 | 0 of 800 (target at most 15%) |
| competitors per season | 8 | 8 |

Average final rank of the competent player among 8: 5.8 before, 7.4 after (the AI profiles gained more than it did);
the top player ranks 6.3 on average. The AI growth hackers and aggressive competitors (about 50,000 to 59,000 MRR) set the
pace; the other three profiles sit at 26,000 to 30,000, so the profiles are really different.

**Not met in round 2 (closed by 28.4):**
- *Cash crunch in 60 to 100% of AI seasons* (28.2): the AI never misses a payroll, because every profile keeps a runway
  floor of 3 or more months before hiring or spending. It would need a riskier AI or random cash shocks; it changes AI
  design (AI_DESIGN.md), so it was not done in this round. Seasons with the scripted players show crunches only for the
  idle player (100%).
- *Top policy 95th percentile above EUR 150,000* (28.2): the scripted top player reaches about 40,000. The scripted
  policies stay inside two segments and never sell to medium businesses; a human with sales staff and three products
  has room the script does not use, but this was not verified.
- Bounds on 200 seeds and the Gini of market share were not computed; the bands above use 100 seeds per policy.

### 28.4 Calibration of the round 3 engine (2026-11-22, economy track)

Reference run: **200 seeds per policy**, `npm run sim -- --seeds 1-200 --policy none|idle|competent|top`, eight competitors
per season (the scripted player is one seat, seven AI; `none` is eight AI). Changes since 28.3:

- **Cash shock events** (22.4) and a **riskier, better protected AI** (AI_DESIGN 6 and 8): growth hacker `minRunwayMonths`
  3 to 1, aggressive competitor 4 to 1.5 (the schema now accepts decimals); every AI keeps a gross payroll cushion of
  `minRunwayMonths / 4` months of payroll before hiring, and stops all marketing and outsourcing the day payroll is
  overdue.
- **Medium businesses** (`data/industries/saas.json`): `monthlyProspectBp` 400 to 500 and `baseConversionBp` 800 to 900.
  The AI never contests this segment (no sales team), so only players who build one are affected.
- **Scripted players** (`tools/bot-policies.ts`): competent and top now share one routine with different parameters
  (`POLICY_PARAMS`). *Competent*: one freelancer product, marketing at 12% of revenue plus a slice of spare cash, one or
  two developers, no outside money. *Top*: investors (growth fund, seed fund, business angel in that order) when the
  runway falls under 9 months, a second product for medium businesses once MRR reaches EUR 2,500 with a sales team of two to
  six managers hired against a short runway (a manager pays for himself within months), at most seven developers,
  marketing capped at one half-saturation spend per product, no outsourcing (it cost more than it returned: median MRR
  96,000 with it against 125,000 without, over 20 seeds), and a six month runway rule for every other hire.

| Result (200 seeds) | Value | Band |
|---|---|---|
| Competitor count per season | 8 (stand-in seats, 31) | 8 |
| **Competent** MRR at months 6 / 12 / 18 / 24 (median) | 3,677 / 14,174 / 25,916 / **34,713** | month 24 in 20,000 to 60,000 |
| Competent month 24 5th / 95th percentile | 29,114 / 39,293 | 5th above 5,000 |
| **Competent average final rank** (of 8) | **4.05** (rank 3 to 5 in 91% of seasons) | 3 to 5 |
| **Top** MRR at months 6 / 12 / 18 / 24 (median) | 10,540 / 40,063 / 71,183 / **118,596** | |
| **Top** month 24 5th / 95th percentile | 85,230 / **159,655** | 95th at least 150,000 |
| Top average rank / bankrupt | 1.8 / 2 of 200 | |
| Idle player | bankrupt 100%, MRR under 25% of peak in 100% | 90% |
| AI profile medians at month 24 (8 AI, n 200 to 400) | aggressive 49,584, growth hacker 57,299, strategic 28,833, financial manager 25,394, innovator 24,850 | |
| best / weakest AI profile | factor **2.3** | within 3 |
| **AI seasons with at least one cash crunch** | **73%** (none), 71% (competent), 76% (top) | 60 to 100% |
| AI companies with a missed payroll | growth hacker 47 to 72%, aggressive 69 to 73%, others 0 to 5% | |
| **AI companies bankrupt** | **0 of 1,600** | at most 10% |
| **Gini of market share** (end of season, 8 companies) | median 0.21 (5th 0.19, 95th 0.23) with 8 AI; 0.19 with the competent player; 0.32 with the top player | |

Reading the table: the AI profiles are really different (growth hackers and aggressive competitors end near 50,000 to
57,000, the three careful profiles at 25,000 to 29,000, a factor 2.3), a careful newcomer finishes in the middle of
the table, and an excellent player who funds growth and sells to medium businesses reaches 119,000 MRR at the median
and 160,000 at the 95th percentile. The risky AI profiles are the ones that get squeezed by the shock events; the
financial manager keeps a cushion and does not miss payroll. The top player ranks high despite a founder stake of about
30% after two rounds, so the ranking still rewards scale.

The 95th percentile band of the top policy is met only with the medium business recalibration; with the old medium
values the same policy reached about 140,000 (40 seeds). That is a calibration of the model toward the design target
(28.2 step 5), not a change of the target.

**Still open.** The Gini coefficient is measured on the final market share of the eight companies of each seed; the tool
prints its median and 5th and 95th percentile. Funding rounds taken per seed are not reported.

## 29. Parameter index

| File | Contents |
|---|---|
| `shared/rules/economy.json` | ruleset version, calendar, starting capital, incorporation fee, minimum contribution, founder shares, employer payroll cost, recruitment and severance months, software cost, card fee, tax rate and rules, insolvency and bankruptcy days, home office rent, founder output, hiring limits, marketing limit, productivity and motivation formulas, KPI windows, valuation coefficients, financing and loan rules, event scheduler |
| `shared/rules/season_presets.json` | `standard`, `blitz`, `test`: msPerTick, duration, participants |
| `shared/rules/ranking.json` | overall weights, averaging window, metric windows and minimums, stability and sustainability composition, innovation bonus, tie-breakers, secondary rankings |
| `data/industries/saas.json` | segments: market size and growth, reference price, price sensitivity, quality expectation and drift and slope, conversion, prospect flow, churn, payment terms and bad debt, hosting cost, sales need and capacity, awareness; first-mover bonus |
| `data/products/saas_product.json` | development points to quality curve, quality scale, launch threshold, obsolescence, price limits, product limit, outsourced development tiers |
| `data/employees/roles.json` | role salary ranges and output model |
| `data/employees/candidate_generation.json` | pool sizes and refresh, skill and experience distributions, asking salary formula, offer acceptance and company appeal |
| `data/employees/names.json` | fictional first and last names |
| `data/events/events.json` | event templates |
| `data/competitors/ai_companies.json` | fictional AI company identities |
| `data/ai_profiles/<id>.json` | five AI behaviour profiles |
| `data/investors/archetypes.json` | investor archetypes, requirements, criteria, pricing |
| `shared/constants/accounts.ts` | chart of accounts (code, not data) |
| `shared/constants/transaction-types.ts` | transaction types and cash-flow categories (code, not data) |
| `shared/constants/catalog-ids.ts` | ids of industries, segments, roles, AI profiles, investor archetypes, season presets |

Schemas: `shared/schemas/data/*.ts`; the index `DATA_FILE_SCHEMAS` maps each file above to its schema, and `tests/simulation/data-files.test.ts` validates every file and rejects orphans.

## 30. Invariants enforced by tests

Ledger and money:

1. Every journal entry balances per entity (`Σ debit = Σ credit`), has at least 2 lines, one-sided lines, safe-integer cents, allowed accounts.
2. Σ debit = Σ credit over the whole ledger at every tick.
3. Entries are immutable; every reversal references an existing, previously unreversed entry and mirrors it exactly.
4. Company cash is never negative at any tick.
5. Person invariant: `Cash + Investments in shares = Owner equity`.
6. Balance sheet identity `Assets = Liabilities + Equity` at every tick for every company.
7. Account 3000 Share capital equals total contributions plus equity rounds.
8. AR balance equals the open receivable items; AP balance equals the unpaid hosting accruals; 2100 equals unpaid payroll; 2500 equals the sum of outstanding loan principals.
9. Net income equals revenue + other income − all expenses over the same entries; cash-flow statement closes to the cash balance.

Rounding and splitting:

10. Largest-remainder splits sum exactly to the total; even spreading sums exactly to the amount.
11. Rounding is half to even for every conversion (property tests with fast-check).
12. No float value is stored, compared or posted without quantization.

Time and determinism:

13. 1 tick = 1 hour; 24 ticks per day, 720 per month, 8,640 per year; presets give 30 real days (standard) and 24 real hours (blitz).
14. Same seed + same ordered command log → byte-identical snapshots and ledger.
15. Replay from a snapshot plus the later commands equals the uninterrupted run.

Market and company:

16. Segment ids equal `SEGMENT_IDS`; role ids equal `ROLE_IDS`; one AI profile file per `AI_PROFILE_IDS`; archetype ids equal `INVESTOR_ARCHETYPE_IDS`.
17. Active customers never exceed the segment's potential customers; never negative.
18. Quality is within 0 to 1000 and monotonic in development points; the quality curve has diminishing returns.
19. Awareness is within 0 to 10,000 bp; spending more never lowers the gain; the gain is concave in spend.
20. Choice probabilities of products plus the outside option sum to one before quantization; Σ quantized ppm ≤ 1,000,000.
21. Cap table shares sum to `sharesOutstanding`; an equity round at or below model valuation never increases founder stake value.
22. Offer pre-money ≤ model equity value; investor stake ≤ `maxStakeBp`.
23. Loan schedule: Σ principal = principal drawn; outstanding reaches 0 at the final installment; installments are identical on repeated computation.
24. Insolvency at 30 and bankruptcy at 60 days of overdue obligations; bankrupt companies rank below all solvent ones.

Data files:

25. Every file under `data/` and `shared/rules/` parses against its schema and is listed in the index (no orphan file).
26. AI weights and ranking weights sum to 10,000; investor and loan criteria weights sum to 10,000.
27. Event effect targets are valid; segment-scoped events carry only segment-capable targets; event ids unique.
28. First and last names unique; salary ranges ordered (min below max).
29. All strings in data files are English (ASCII) text.

## 31. Seats, registration and AI stand-ins (round 3)

A season always has **exactly 8 companies** (`capacity`). Human seats are reserved at creation (`ENTREPRENEUR_SEATS`, default
3) and unclaimed ones used to stay empty, which left a one-player season with 6 companies.

- **Registration window.** `rules.seats.registrationDays` (default 14 game days). During it a human may claim any
  unclaimed seat.
- **Stand-ins.** Every human seat carries, from season creation, the AI identity it takes if nobody claims it (founder,
  company name and profile drawn from the season seed, `Participant.standIn`). Stand-ins **wait idle** until the window
  closes, then `fillOpenSeats` (called once per day by `SeasonRuntime.advanceDays`, before the AI agents) turns every seat
  without an account into an AI participant (`kind: 'ai'`, `standInActive: true`) that founds a company at its next
  review. A seat with an account never converts, even if its owner has not founded a company yet.
- **Why idle.** A stand-in that has not founded a company cannot be displaced and a stand-in that has acted can never be
  removed (an AI is never removed mid-season). Waiting makes the rule trivial: the window is the only time seats change
  hands, and a human who logs in after it finds no free seat (`SEASON_FULL`). The first 14 days cost the stand-ins
  nothing a human would not also have lost: nobody founds a company on day 0.
- **View.** `view.seats = { total, humans, ai, open, registrationEndsDay }`: humans are claimed seats, open are unclaimed
  seats still turning into AI at `registrationEndsDay`, ai includes converted stand-ins. `humans + ai + open = total`.
- **Public rules** (`view.rules`, from the constants the handlers enforce, so no client has to hard-code a limit):
  `company { incorporationFeeCents, minCapitalCents }` (the contribution must cover the fee plus EUR 1),
  `loans { minPrincipalCents, maxPrincipalCents, maxMrrMultiple, termMonths: [24], annualRateBp: 800, rateTable }`,
  `outsourcing { maxMonthlyCents, tiers: [{ upToPoints, upToMonthlyBudgetCents, centsPerPoint }] }` (`upToPoints` is the
  points a month the cheaper tier buys, `null` for the last tier) and `seats { registrationDays }`, next to the earlier
  `maxOutsourcedMonthlyCents` which stays.
- **Accounts.** `Participant.accountId?` is set by the auth layer; the season archive stores it per human row and the view
  matches a player's season history on it when present, on the name they played under otherwise.

**Nobody joined yet.** If the window closes while no human seat is claimed (typically a local single-player server started before the game), every seat stays open; the first human to log in claims one and the remaining unclaimed seats turn into AI stand-ins at the next day step (`seats.ts`, test "keeps every seat open after the window until a first human joins"). This prevents a player from being locked out of their own local season.

## Implementation status (2026-11-22)

Implemented in `server/src/simulation/season/` (modules behind the `engine.ts` facade: `season-setup`, `commands*`,
`season-clock`, `market`, `marketing`, `development`, `people`, `monthly-close`, `queries`) with tests in
`tests/simulation/season-engine.test.ts` and the golden determinism fingerprints in
`tests/seasons/golden-determinism.test.ts` (a deliberate rule change that alters them must re-record them):
endowment, capital contribution, incorporation fee (4–5), ledger postings for every flow (6–8),
monthly card billing with fees and invoices with receivables, collection and bad debt (10.1–10.2),
hosting accrued to payables and paid the next month (10.4), payroll accrual and payment with
overdue tracking and bankruptcy after 60 days (10.3, 21), development points, obsolescence and the
quality curve (12, outsourcing excepted), prospects, multinomial-logit choice with outside option,
first-mover bonus, conversion carries and quality-adjusted churn (13), marketing spend, awareness
with diminishing returns and word of mouth, marketing-specialist efficiency (14), B2B sales
coverage (15, simplified: no sales utility term), employees, productivity and the shared candidate
pool (16), valuation v1 = net assets + ARR × multiple (19, simplified), events (22), rankings (23).

Simplifications decided by default (night of 22/11): one engine step per game day; recruitment fee
= one month of asking salary paid in cash; severance = one month of salary; income tax is not
simulated yet (bank loans and equity rounds are: `REQUEST_LOAN`, `REQUEST_FINANCING` and investor offers).


## Implementation note — salary changes (decided by default, night of 22/11)

`SET_EMPLOYEE_SALARY` accepts a monthly salary between 80% of the role's market minimum and 150% of its market maximum. The v1 engine's motivation target is 70 at the market reference salary (midpoint of the role band), plus or minus 4 points per 10% above or below it, clamped to 30–95; motivation moves one point a day toward it. A pay cut lowers motivation by 10 immediately. Payroll accrues the new salary from the day of the change (section 16).

## Implementation status (2026-11-22, build round 2, server track)

Added to the v1 engine: hiring offers with competition and the appeal model (16.9), notifications (21), windowed growth
and margin with n/a in the secondary rankings (23.5), partial payroll payments with daily arrears retry (21), the
calibration harness and its table (28.3). Modules: `hiring`, `commands-hiring`, `notifications`, `public-rules`,
`ranking`. The golden fingerprints in `tests/seasons/golden-determinism.test.ts` were re-recorded on purpose for these
changes. The view fields and the protocol additions are documented in MULTIPLAYER.md.

## Implementation status (2026-11-22, build round 3, economy track)

Added: AI stand-ins and the registration window (31), `view.seats` and the `company`, `loans`, `outsourcing` and `seats`
rules, four cash shock events (22.4), the continuous financial management score (23.5), a riskier AI with a payroll
cushion and a distress reflex (AI_DESIGN 6 and 8), the medium business recalibration and the 200 seed calibration with
Gini of market share (28.4). Modules: `seats`; changes in `events`, `monthly-close`, `ranking`, `public-rules`. The golden
fingerprints were re-recorded on purpose. Three server files that held stray cp1252 euro bytes (shown as a replacement
character in notification texts) were re-encoded as UTF-8.

## 32. Hourly clock and founder needs (round 4, server track)

- **Clock.** 1 game day = 24 ticks (game hours); live pace is 5 real minutes per day (12.5 s per hour). Everything economic still runs once per day, on the last hour (23:00 to 00:00). `state.hour` is 0-23. Daily-only runs are unchanged (golden fingerprints kept).
- **Night.** Hours 22:00-06:00 (`data/world/founder_needs.json`, `nightStartHour` / `nightEndHour`).
- **Needs.** Each founder has `energy`, `physical` (health), `mental`, integers 0-100. Per-hour deltas depend on the activity: sleeping (+10 energy), working (-6), gym (+8 physical), park (+7 mental), cafe (+3 energy), socialising (+4 mental), commuting, idle. Awake at night costs extra (-2 energy, -1 mental).
- **Productivity.** Weighted need (energy 50, physical 20, mental 30) maps to a multiplier (min 20%, full at 60). The multiplier scales the founder's effective work hours (max 12 a day) and so development and sales capacity. Sleeping founders do no work.
- **Exhaustion.** Energy under 10 for 24 hours in a row triggers a burnout: the founder rests at home for the rest of the day plus 2 days, cannot work, give commands that need presence or interact socially. `MEET_CLIENTS` costs 3 working hours of energy, once a day, and adds one sales manager of capacity for that day.
- **Activity source.** `FOUNDER_ACTIVITY` is system-only: derived from the human's presence (bed = sleeping, desk, gym, park, cafe) or from the deterministic AI routine. Logged with source `system` so crash replay is exact.

## 33. Social economy (round 4, server track)

- **Relations.** Pair score -100..+100 (tiers: enemy, rival, neutral, acquaintance, friend, ally). `SOCIAL_INTERACT` talk (+2, +3 cafe, +4 plaza), compliment (+5), insult (-10, target mental -3), each with a cooldown. Public reputation 0-100 per founder.
- **Friendship and rivalry.** Friend request (score at least 20) accepted sets the score to 50. `DECLARE_RIVALRY` caps the score at -30 and costs reputation; `MAKE_PEACE` / `RESPOND_PEACE` resets to 0 and ends price wars.
- **Partnership** (friends only): co-marketing (shared budget) or referral (15% share), 7-90 days, 3 active per company.
- **Founder loan** (friends only): 500-50,000 EUR, rate up to 30%, 30-360 days, from the company or from the founder's personal account; accepted loans post balanced journal entries on both sides, monthly installments, default hurts reputation and relation.
- **Hostile actions** (rivals only), each with a counter: **poach** an employee (recruiter fee, resolves in 24 h, defended by `RETENTION_BONUS`); **smear campaign** (daily awareness loss for 7 days, reduced by `PR_RESPONSE`); **price war** (30 days, churn and price sensitivity on one segment; answered by a price war or by peace).
- **AI founders** follow a deterministic daily routine (home, work, gym, park, cafe) and a sparing social AI; they appear as NPCs in the presence list.
