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
] as const;

export type CommandType = (typeof COMMAND_TYPES)[number];

export const COMMAND_SOURCES = ['human', 'ai', 'system'] as const;
export type CommandSource = (typeof COMMAND_SOURCES)[number];
