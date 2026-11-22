/**
 * Command dispatch: identity and season checks, then one handler per command type. Human and AI
 * commands take exactly this path; nothing here trusts the caller beyond its participant id.
 */
import { parseCommand } from './command-parser.ts';
import { fail } from './command-types.ts';
import type { CommandResult } from './command-types.ts';
import { createCompany, createProduct, launchProduct, setMarketingBudget, setProductPrice, topUpCapital } from './commands-company.ts';
import { answerOffer, requestFinancing, requestLoan } from './commands-finance.ts';
import { hireCandidate, makeHireOffer, withdrawHireOffer } from './commands-hiring.ts';
import { fireEmployee, setEmployeeSalary, setOutsourcedBudget } from './commands-team.ts';
import { applyWorldCommand, isWorldCommand } from './commands-world.ts';
import { companyById } from './queries.ts';
import type { CommandSource } from '../../../../shared/constants/command-types.ts';
import type { SeasonState } from './state.ts';

/**
 * Applies one command for a participant: validates, then mutates the season through the ledger.
 * `source` is `human` for players and AI decisions, `system` for what the server derives itself
 * (FOUNDER_ACTIVITY from presence or the AI routine).
 */
export function applyCommand(state: SeasonState, participantId: string, raw: unknown, source: CommandSource = 'human'): CommandResult {
  if (state.status !== 'running') return fail('SEASON_ENDED', 'The season is over');
  const participant = state.participants.find((p) => p.id === participantId);
  if (participant === undefined) return fail('UNKNOWN_PARTICIPANT', 'Not a participant of this season');
  const parsed = parseCommand(raw);
  if ('ok' in parsed) return parsed;
  const cmd = parsed;

  if (cmd.type === 'CREATE_COMPANY') return createCompany(state, participant, cmd);
  if (isWorldCommand(cmd)) return applyWorldCommand(state, participant, cmd, source);

  const company = participant.companyId === null ? undefined : companyById(state, participant.companyId);
  if (company === undefined) return fail('NO_COMPANY', 'Create a company first');
  if (company.status !== 'active') return fail('BANKRUPT', 'Your company is bankrupt');

  switch (cmd.type) {
    case 'TOP_UP_CAPITAL':
      return topUpCapital(state, participant, company, cmd);
    case 'CREATE_PRODUCT':
      return createProduct(state, company, cmd);
    case 'SET_PRODUCT_PRICE':
      return setProductPrice(state, company, cmd);
    case 'LAUNCH_PRODUCT':
      return launchProduct(state, company, cmd);
    case 'SET_MARKETING_BUDGET':
      return setMarketingBudget(state, company, cmd);
    case 'SET_OUTSOURCED_DEV_BUDGET':
      return setOutsourcedBudget(company, cmd);
    case 'SET_EMPLOYEE_SALARY':
      return setEmployeeSalary(company, cmd);
    case 'HIRE_CANDIDATE':
      return hireCandidate(state, company, cmd);
    case 'MAKE_HIRE_OFFER':
      return makeHireOffer(state, company, cmd.candidateId, cmd.salaryCents);
    case 'WITHDRAW_HIRE_OFFER':
      return withdrawHireOffer(state, company, cmd);
    case 'FIRE_EMPLOYEE':
      return fireEmployee(state, company, cmd);
    case 'REQUEST_FINANCING':
      return requestFinancing(state, company, cmd);
    case 'REQUEST_LOAN':
      return requestLoan(state, company, cmd);
    case 'ACCEPT_OFFER':
    case 'DECLINE_OFFER':
      return answerOffer(state, company, cmd);
  }
}
