/**
 * Hostile actions between rivals (ECONOMY_RULES 33.5), each with a counter:
 * - POACH_EMPLOYEE: recruiter fee at once, resolves after `resolveHours` with a seeded roll; the
 *   target can answer RETENTION_BONUS (paid at once) to cut the success chance;
 * - SMEAR_CAMPAIGN: the target loses awareness every day for `days` and some reputation; the target
 *   can answer PR_RESPONSE to cut the effect;
 * - DECLARE_PRICE_WAR: for `days` both companies' customers in the segment react more to price
 *   (market.ts); ends early when peace is made.
 */
import { ACCOUNTS } from '../../../../shared/constants/accounts.ts';
import { socialRules } from '../world/world-data.ts';
import { fail } from './command-types.ts';
import type { CommandResult, WorldCommand } from './command-types.ts';
import { activeCompanyOf } from './commands-partnership.ts';
import { isParticipant, otherParticipant } from './commands-social.ts';
import { entry, line, newId } from './helpers.ts';
import { notify } from './notifications.ts';
import { salaryBand } from './people.ts';
import { cashOf, productsOf } from './queries.ts';
import { MAX_EMPLOYEES } from './rules.ts';
import { adjustReputation, adjustScore, areRivals, currentTick, founderLabel, pushFeed, socialOf } from './social-state.ts';
import type { Company, HostileAction, Participant, SeasonState } from './state.ts';

type Of<T extends WorldCommand['type']> = Extract<WorldCommand, { type: T }>;

const eur = (cents: number) => `€${Math.round(cents / 100).toLocaleString('en-GB')}`;

function spend(state: SeasonState, company: Company, account: number, type: 'HOSTILE_ACTION_SPEND' | 'RETENTION_BONUS', memo: string, cents: number): void {
  entry(state, type, memo, [line(company.id, account, cents, 0), line(company.id, ACCOUNTS.CASH.code, 0, cents)]);
}

/** Common checks: the target exists, is a rival, and both companies are active. */
function rivalTarget(state: SeasonState, actor: Participant, targetId: string): { target: Participant; targetCo: Company } | CommandResult {
  const target = otherParticipant(state, actor, targetId);
  if (!isParticipant(target)) return target;
  const targetCo = activeCompanyOf(state, target);
  if (targetCo === undefined) return fail('TARGET_NO_COMPANY', 'That founder has no active company');
  if (!areRivals(state, actor.id, target.id)) return fail('NOT_RIVALS', 'Hostile actions need a rivalry first');
  return { target, targetCo };
}

function hostile(state: SeasonState, base: Pick<HostileAction, 'kind' | 'byId' | 'targetId'> & Partial<HostileAction>): HostileAction {
  const h: HostileAction = {
    id: newId(state, 'hostile'),
    status: 'active',
    startTick: currentTick(state),
    resolvesTick: null,
    endsDay: state.day,
    employeeId: null,
    salaryCents: 0,
    retentionBonusCents: 0,
    budgetCents: 0,
    prBudgetCents: 0,
    effectBp: 0,
    segmentId: null,
    ...base,
  };
  socialOf(state).hostile.push(h);
  return h;
}

export function poachEmployee(state: SeasonState, actor: Participant, company: Company, cmd: Of<'POACH_EMPLOYEE'>): CommandResult {
  const r = rivalTarget(state, actor, cmd.targetId);
  if ('ok' in r) return r;
  const employee = r.targetCo.employees.find((e) => e.id === cmd.employeeId);
  if (employee === undefined) return fail('NOT_FOUND', 'That person does not work there');
  if (socialOf(state).hostile.some((h) => h.kind === 'poach' && h.status === 'pending' && h.employeeId === employee.id)) return fail('ALREADY_PENDING', 'Someone is already trying to hire that person');
  const band = salaryBand(employee.role);
  if (cmd.salaryCents < band.min || cmd.salaryCents > band.max) return fail('INVALID_SALARY', `Salary for this role: ${eur(band.min)} to ${eur(band.max)} a month`);
  if (company.employees.length >= MAX_EMPLOYEES) return fail('TEAM_FULL', 'Your team is full');
  const rules = socialRules();
  const fee = Math.floor((cmd.salaryCents * rules.poach.recruiterFeeBp) / 10_000);
  if (cashOf(state, company.id) < fee) return fail('INSUFFICIENT_FUNDS', `The recruiter fee is ${eur(fee)}`);
  if (fee > 0) spend(state, company, ACCOUNTS.RECRUITMENT.code, 'HOSTILE_ACTION_SPEND', 'Recruiter fee (poaching)', fee);
  const h = hostile(state, {
    kind: 'poach',
    byId: actor.id,
    targetId: r.target.id,
    status: 'pending',
    resolvesTick: currentTick(state) + rules.poach.resolveHours,
    employeeId: employee.id,
    salaryCents: cmd.salaryCents,
    budgetCents: fee,
  });
  adjustReputation(state, actor.id, rules.reputation.poachActor);
  notify(state, r.target.id, {
    kind: 'hostile_action',
    severity: 'warning',
    title: 'Poaching attempt',
    body: `${founderLabel(actor.id)} offered ${employee.name} ${eur(cmd.salaryCents)} a month. Pay a retention bonus within a day to keep them.`,
  });
  return { ok: true, id: h.id, message: `Offer made to ${employee.name}; the answer comes within a day.` };
}

export function retentionBonus(state: SeasonState, actor: Participant, company: Company, cmd: Of<'RETENTION_BONUS'>): CommandResult {
  const employee = company.employees.find((e) => e.id === cmd.employeeId);
  if (employee === undefined) return fail('NOT_FOUND', 'Not one of your employees');
  const h = socialOf(state).hostile.find((x) => x.kind === 'poach' && x.status === 'pending' && x.employeeId === employee.id && x.targetId === actor.id);
  if (h === undefined) return fail('NOT_FOUND', 'Nobody is trying to poach that employee');
  if (cmd.bonusCents <= 0 || cmd.bonusCents > employee.salaryCents * 6) return fail('INVALID_AMOUNT', 'Bonus: up to six months of salary');
  if (cashOf(state, company.id) < cmd.bonusCents) return fail('INSUFFICIENT_FUNDS', 'Not enough cash for that bonus');
  spend(state, company, ACCOUNTS.SALARIES.code, 'RETENTION_BONUS', `Retention bonus ${employee.name}`, cmd.bonusCents);
  h.retentionBonusCents += cmd.bonusCents;
  employee.motivation = Math.min(100, employee.motivation + 10);
  return { ok: true, id: h.id, message: `${employee.name} received a retention bonus of ${eur(cmd.bonusCents)}.` };
}

/** Success chance of a poaching attempt in bp: salary uplift, the employee's motivation, the retention bonus. */
export function poachChanceBp(currentSalary: number, offeredSalary: number, motivation: number, retentionBonusCents: number): number {
  const rules = socialRules().poach;
  const upliftPct = Math.trunc(((offeredSalary - currentSalary) * 100) / Math.max(1, currentSalary));
  const retention = Math.floor((retentionBonusCents * rules.retentionPerSalaryBp) / Math.max(1, currentSalary));
  const chance = rules.baseChanceBp + upliftPct * rules.chancePerUpliftPctBp - (motivation - 50) * rules.motivationChanceBp - retention;
  return Math.max(rules.minChanceBp, Math.min(rules.maxChanceBp, chance));
}

export function smearCampaign(state: SeasonState, actor: Participant, company: Company, cmd: Of<'SMEAR_CAMPAIGN'>): CommandResult {
  const r = rivalTarget(state, actor, cmd.targetId);
  if ('ok' in r) return r;
  const rules = socialRules();
  if (cmd.budgetCents < rules.smear.minBudgetCents || cmd.budgetCents > rules.smear.maxBudgetCents) return fail('INVALID_BUDGET', `Budget: ${eur(rules.smear.minBudgetCents)} to ${eur(rules.smear.maxBudgetCents)}`);
  if (socialOf(state).hostile.some((h) => h.kind === 'smear' && h.status === 'active' && h.byId === actor.id && h.targetId === r.target.id)) return fail('ALREADY_ACTIVE', 'Your campaign is still running');
  if (cashOf(state, company.id) < cmd.budgetCents) return fail('INSUFFICIENT_FUNDS', 'Not enough cash for that budget');
  spend(state, company, ACCOUNTS.MARKETING.code, 'HOSTILE_ACTION_SPEND', 'Smear campaign', cmd.budgetCents);
  const effectBp = Math.min(rules.smear.maxDailyAwarenessBp, Math.floor(cmd.budgetCents / rules.smear.awarenessBpPerBudgetCents));
  const h = hostile(state, { kind: 'smear', byId: actor.id, targetId: r.target.id, endsDay: state.day + rules.smear.days, budgetCents: cmd.budgetCents, effectBp });
  adjustReputation(state, r.target.id, -Math.min(rules.reputation.smearMax, Math.floor(cmd.budgetCents / rules.reputation.smearPerBudgetCents)));
  adjustScore(state, actor.id, r.target.id, rules.smear.relation);
  pushFeed(state, 'smear', `Damaging rumours about ${founderLabel(r.target.id)} are spreading.`);
  notify(state, r.target.id, { kind: 'hostile_action', severity: 'warning', title: 'Smear campaign', body: `${founderLabel(actor.id)} is running a smear campaign against you. A PR response can limit the damage.` });
  return { ok: true, id: h.id, message: `Smear campaign launched for ${rules.smear.days} days.` };
}

export function prResponse(state: SeasonState, actor: Participant, company: Company, cmd: Of<'PR_RESPONSE'>): CommandResult {
  const h = socialOf(state).hostile.find((x) => x.id === cmd.campaignId && x.kind === 'smear' && x.targetId === actor.id && x.status === 'active');
  if (h === undefined) return fail('NOT_FOUND', 'No running smear campaign against you with that id');
  if (cmd.budgetCents <= 0) return fail('INVALID_BUDGET', 'Budget must be positive');
  if (cashOf(state, company.id) < cmd.budgetCents) return fail('INSUFFICIENT_FUNDS', 'Not enough cash for that budget');
  const rules = socialRules();
  spend(state, company, ACCOUNTS.MARKETING.code, 'HOSTILE_ACTION_SPEND', 'PR response', cmd.budgetCents);
  const before = h.effectBp;
  h.prBudgetCents += cmd.budgetCents;
  const reductionBp = Math.min(rules.smear.prMaxReductionBp, Math.floor((h.prBudgetCents * rules.smear.prMaxReductionBp) / h.budgetCents));
  const base = Math.min(rules.smear.maxDailyAwarenessBp, Math.floor(h.budgetCents / rules.smear.awarenessBpPerBudgetCents));
  h.effectBp = Math.floor((base * (10_000 - reductionBp)) / 10_000);
  const hit = Math.min(rules.reputation.smearMax, Math.floor(h.budgetCents / rules.reputation.smearPerBudgetCents));
  const restored = Math.floor((hit * (before - h.effectBp)) / Math.max(1, base));
  if (restored > 0) adjustReputation(state, actor.id, restored);
  return { ok: true, id: h.id, message: `PR response running: the campaign's effect is cut by ${Math.round(reductionBp / 100)}%.` };
}

export function declarePriceWar(state: SeasonState, actor: Participant, company: Company, cmd: Of<'DECLARE_PRICE_WAR'>): CommandResult {
  const r = rivalTarget(state, actor, cmd.targetId);
  if ('ok' in r) return r;
  const serves = (c: Company) => productsOf(state, c).some((p) => p.segments.includes(cmd.segmentId));
  if (!serves(company) || !serves(r.targetCo)) return fail('NO_PRODUCT_IN_SEGMENT', 'Both companies need a product in that segment');
  const between = (h: HostileAction) => (h.byId === actor.id && h.targetId === r.target.id) || (h.byId === r.target.id && h.targetId === actor.id);
  if (socialOf(state).hostile.some((h) => h.kind === 'price_war' && h.status === 'active' && h.segmentId === cmd.segmentId && between(h))) return fail('ALREADY_ACTIVE', 'A price war is already running there');
  const rules = socialRules();
  const h = hostile(state, { kind: 'price_war', byId: actor.id, targetId: r.target.id, endsDay: state.day + rules.priceWar.days, segmentId: cmd.segmentId });
  adjustScore(state, actor.id, r.target.id, rules.priceWar.relation);
  pushFeed(state, 'price_war', `${founderLabel(actor.id)} declared a price war on ${founderLabel(r.target.id)}.`);
  notify(state, r.target.id, { kind: 'hostile_action', severity: 'warning', title: 'Price war', body: `${founderLabel(actor.id)} declared a price war on you for ${rules.priceWar.days} days. Customers will compare prices closely.` });
  return { ok: true, id: h.id, message: `Price war declared for ${rules.priceWar.days} days.` };
}
