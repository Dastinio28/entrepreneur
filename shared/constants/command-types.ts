/**
 * Player and AI command types (MVP catalog). Humans and AI companies submit exactly
 * the same commands through the same validation pipeline.
 * Payload schemas are defined in Phase 2; see docs/MULTIPLAYER.md and docs/ECONOMY_RULES.md.
 */

export const COMMAND_TYPES = [
  'CREATE_COMPANY',
  'TOP_UP_CAPITAL',
  'CREATE_PRODUCT',
  'SET_PRODUCT_PRICE',
  'LAUNCH_PRODUCT',
  'SET_MARKETING_BUDGET',
  'SET_OUTSOURCED_DEV_BUDGET',
  'HIRE_CANDIDATE',
  'MAKE_HIRE_OFFER',
  'WITHDRAW_HIRE_OFFER',
  'FIRE_EMPLOYEE',
  'SET_EMPLOYEE_SALARY',
  'REQUEST_FINANCING',
  'REQUEST_LOAN',
  'ACCEPT_OFFER',
  'DECLINE_OFFER',
  // Round 4: the world and the social layer (ECONOMY_RULES 32-33, MULTIPLAYER 13).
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
  /** System only: written by the server from presence or the AI routine, never accepted from a client. */
  'FOUNDER_ACTIVITY',
] as const;

export type CommandType = (typeof COMMAND_TYPES)[number];

export const COMMAND_SOURCES = ['human', 'ai', 'system'] as const;
export type CommandSource = (typeof COMMAND_SOURCES)[number];
