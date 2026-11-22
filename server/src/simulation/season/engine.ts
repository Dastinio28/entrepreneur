/**
 * Season engine: the authoritative SaaS economy. Pure TypeScript, no I/O, deterministic for a given
 * seed and command sequence. This file is the public facade; the logic lives in cohesive modules:
 *
 * - season-setup   createSeason, participants, AI fill
 * - seats          registration window, AI stand-ins for unclaimed seats
 * - commands*      command parsing, dispatch and handlers (company, team, finance)
 * - season-clock   stepDay: the order of the daily processes, bankruptcy, season end
 * - market         prospects, product choice, churn, monthly market growth
 * - marketing      daily spend, awareness
 * - development    daily development output and quality
 * - people         candidate market, salary bands, motivation
 * - monthly-close  billing, collections, hosting, payroll, loans, KPI snapshot
 * - queries        read-only questions (cash, MRR, burn, productivity)
 *
 * The engine steps one game HOUR at a time (`stepHour`, round 4): founder needs and hourly social
 * processes every hour, the economic day (`stepDay`) on the last hour. Tests and tools may still step
 * whole days with `stepDay`; then founders contribute the flat legacy output (ECONOMY_RULES 32).
 */
export { parseCommand } from './command-parser.ts';
export type { Command, CommandResult } from './command-types.ts';
export { applyCommand } from './commands.ts';
export { outsourcedDaily } from './outsourcing.ts';
export { motivationTarget, salaryBand } from './people.ts';
export { cashOf, companyById, customersOf, monthlyBurnOf, monthlyPayrollOf, mrrOf, productivityBp, productsOf } from './queries.ts';
export { INCORPORATION_FEE_CENTS, STARTING_CAPITAL_CENTS } from './rules.ts';
export { fillOpenSeats, seatStatus } from './seats.ts';
export type { SeatStatus } from './seats.ts';
export { stepDay } from './season-clock.ts';
export { HOURS_PER_DAY, stepHour } from './hour-clock.ts';
export { createSeason } from './season-setup.ts';
export type { SeasonSetup } from './season-setup.ts';
