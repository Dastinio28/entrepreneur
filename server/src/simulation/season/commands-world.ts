/**
 * Dispatch of the round 4 commands (founder and social). Humans and AI go through here with the same
 * validation; FOUNDER_ACTIVITY is accepted only from the `system` source.
 */
import type { CommandSource } from '../../../../shared/constants/command-types.ts';
import { fail } from './command-types.ts';
import type { CommandResult, WorldCommand } from './command-types.ts';
import { founderActivity, meetClients } from './commands-founder.ts';
import { offerFounderLoan, respondFounderLoan } from './commands-founder-loan.ts';
import { declarePriceWar, poachEmployee, prResponse, retentionBonus, smearCampaign } from './commands-hostile.ts';
import { activeCompanyOf, endPartnership, proposePartnership, respondPartnership } from './commands-partnership.ts';
import { declareRivalry, makePeace, respondFriendRequest, respondPeace, sendFriendRequest, socialInteract } from './commands-social.ts';
import type { Company, Participant, SeasonState } from './state.ts';

function withCompany(state: SeasonState, participant: Participant, run: (company: Company) => CommandResult): CommandResult {
  if (participant.companyId === null) return fail('NO_COMPANY', 'Create a company first');
  const company = activeCompanyOf(state, participant);
  if (company === undefined) return fail('BANKRUPT', 'Your company is bankrupt');
  return run(company);
}

export function applyWorldCommand(state: SeasonState, participant: Participant, cmd: WorldCommand, source: CommandSource): CommandResult {
  switch (cmd.type) {
    case 'FOUNDER_ACTIVITY':
      return founderActivity(state, participant.id, cmd, source);
    case 'MEET_CLIENTS':
      return withCompany(state, participant, (c) => meetClients(state, participant.id, c));
    case 'SOCIAL_INTERACT':
      return socialInteract(state, participant, cmd);
    case 'SEND_FRIEND_REQUEST':
      return sendFriendRequest(state, participant, cmd);
    case 'RESPOND_FRIEND_REQUEST':
      return respondFriendRequest(state, participant, cmd);
    case 'DECLARE_RIVALRY':
      return declareRivalry(state, participant, cmd);
    case 'MAKE_PEACE':
      return makePeace(state, participant, cmd);
    case 'RESPOND_PEACE':
      return respondPeace(state, participant, cmd);
    case 'PROPOSE_PARTNERSHIP':
      return withCompany(state, participant, (c) => proposePartnership(state, participant, c, cmd));
    case 'RESPOND_PARTNERSHIP':
      return respondPartnership(state, participant, cmd);
    case 'END_PARTNERSHIP':
      return endPartnership(state, participant, cmd);
    case 'OFFER_FOUNDER_LOAN':
      return offerFounderLoan(state, participant, cmd);
    case 'RESPOND_FOUNDER_LOAN':
      return respondFounderLoan(state, participant, cmd);
    case 'POACH_EMPLOYEE':
      return withCompany(state, participant, (c) => poachEmployee(state, participant, c, cmd));
    case 'RETENTION_BONUS':
      return withCompany(state, participant, (c) => retentionBonus(state, participant, c, cmd));
    case 'SMEAR_CAMPAIGN':
      return withCompany(state, participant, (c) => smearCampaign(state, participant, c, cmd));
    case 'PR_RESPONSE':
      return withCompany(state, participant, (c) => prResponse(state, participant, c, cmd));
    case 'DECLARE_PRICE_WAR':
      return withCompany(state, participant, (c) => declarePriceWar(state, participant, c, cmd));
  }
}

const WORLD_TYPES: ReadonlySet<string> = new Set<WorldCommand['type']>([
  'FOUNDER_ACTIVITY',
  'MEET_CLIENTS',
  'SOCIAL_INTERACT',
  'SEND_FRIEND_REQUEST',
  'RESPOND_FRIEND_REQUEST',
  'DECLARE_RIVALRY',
  'MAKE_PEACE',
  'RESPOND_PEACE',
  'PROPOSE_PARTNERSHIP',
  'RESPOND_PARTNERSHIP',
  'END_PARTNERSHIP',
  'OFFER_FOUNDER_LOAN',
  'RESPOND_FOUNDER_LOAN',
  'POACH_EMPLOYEE',
  'RETENTION_BONUS',
  'SMEAR_CAMPAIGN',
  'PR_RESPONSE',
  'DECLARE_PRICE_WAR',
]);

export function isWorldCommand(cmd: { type: string }): cmd is WorldCommand {
  return WORLD_TYPES.has(cmd.type);
}
