/**
 * Season creation: participants (humans first, then AI fill with seeded identities and profiles),
 * the personal endowments and the first candidate pool.
 */
import type { AiProfileId } from '../../../../shared/constants/catalog-ids.ts';
import type { Tick } from '../../../../shared/models/index.ts';
import { seasonEndowmentDraft } from '../finance/entries.ts';
import { createLedger, registerEntity } from '../finance/ledger.ts';
import { createRng } from '../random/prng.ts';
import { catalog, segmentData } from './catalog.ts';
import { post, withRng } from './helpers.ts';
import { refreshCandidates } from './people.ts';
import { STARTING_CAPITAL_CENTS } from './rules.ts';
import type { Participant, SeasonState } from './state.ts';
import { segmentMap } from './state.ts';

export interface SeasonSetup {
  readonly seasonId: string;
  readonly seed: string;
  readonly humans: readonly { readonly id: string; readonly name: string }[];
  /** Total competitors; empty seats are filled with AI companies (default 8). */
  readonly capacity?: number;
  /** Season length in days (default 720 = 24 game months). */
  readonly lengthDays?: number;
}

const AI_PROFILE_ORDER: AiProfileId[] = [
  'growth_hacker',
  'financial_manager',
  'innovator',
  'aggressive_competitor',
  'strategic_entrepreneur',
];

export function createSeason(setup: SeasonSetup): SeasonState {
  const capacity = setup.capacity ?? 8;
  if (setup.humans.length > capacity) throw new Error('More humans than seats');
  const ids = new Set(setup.humans.map((h) => h.id));
  if (ids.size !== setup.humans.length) throw new Error('Duplicate human id');
  const rng = createRng(setup.seed);
  const state: SeasonState = {
    schemaVersion: 1,
    seasonId: setup.seasonId,
    seed: setup.seed,
    capacity,
    day: 0,
    endDay: setup.lengthDays ?? 720,
    status: 'running',
    ledger: createLedger(setup.seasonId),
    rng: rng.getState(),
    nextId: 0,
    participants: [],
    companies: [],
    products: [],
    candidates: [],
    market: segmentMap((s) => ({
      potentialCustomers: segmentData(s).potentialCustomers,
      qualityExpectation: segmentData(s).qualityExpectationPoints,
      firstLiveProductId: null,
      firstLiveDay: null,
    })),
    events: [],
    eventCooldowns: {},
    news: [],
    hireOffers: [],
    notifications: [],
  };
  const addParticipant = (p: Omit<Participant, 'personEntityId' | 'companyId' | 'connected'>) => {
    const participant: Participant = { ...p, personEntityId: `person_${p.id}`, companyId: null, connected: false };
    state.ledger = registerEntity(state.ledger, participant.personEntityId, 'person');
    post(state, seasonEndowmentDraft(participant.personEntityId, 0 as Tick, STARTING_CAPITAL_CENTS));
    state.participants.push(participant);
  };
  for (const h of setup.humans) addParticipant({ id: h.id, name: h.name, kind: 'human', aiProfileId: null, aiCompanyName: null });
  const identities = rng.shuffle(catalog().aiCompanies);
  for (let i = 0; i < capacity - setup.humans.length; i++) {
    const identity = identities[i % identities.length]!;
    addParticipant({
      id: `ai_${i + 1}`,
      name: identity.founderName,
      kind: 'ai',
      aiProfileId: AI_PROFILE_ORDER[i % AI_PROFILE_ORDER.length]!,
      aiCompanyName: identity.companyName,
    });
  }
  state.rng = rng.getState();
  withRng(state, (r) => refreshCandidates(state, r));
  state.news.push({ day: 0, text: `Season ${setup.seasonId} started with ${setup.humans.length} human and ${capacity - setup.humans.length} AI founders.` });
  return state;
}
