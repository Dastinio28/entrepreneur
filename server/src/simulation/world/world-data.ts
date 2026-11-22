/**
 * Read-only world data (round 4): the city layout contract, founder needs and social rules, loaded once
 * from data/world and validated with the zod schemas of shared/schemas/data. Pure lookups only.
 */
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { cityLayoutSchema } from '../../../../shared/schemas/data/city-layout.ts';
import type { CityLayout } from '../../../../shared/schemas/data/city-layout.ts';
import { founderNeedsSchema } from '../../../../shared/schemas/data/founder-needs.ts';
import type { FounderNeedsData } from '../../../../shared/schemas/data/founder-needs.ts';
import { chatFilterSchema, socialRulesSchema } from '../../../../shared/schemas/data/social-rules.ts';
import type { ChatFilterData, SocialRulesData } from '../../../../shared/schemas/data/social-rules.ts';

const ROOT = join(import.meta.dirname, '..', '..', '..', '..');

function load<T>(relativePath: string, parse: (raw: unknown) => T): T {
  return parse(JSON.parse(readFileSync(join(ROOT, relativePath), 'utf8')));
}

export type Place = CityLayout['places'][number];
export type Home = CityLayout['homes'][number];
export type TaxiStand = CityLayout['taxiStands'][number];
export type District = CityLayout['districts'][number];

let layoutCache: CityLayout | undefined;
let needsCache: FounderNeedsData | undefined;
let socialCache: SocialRulesData | undefined;
let chatCache: ChatFilterData | undefined;

export function cityLayout(): CityLayout {
  layoutCache ??= load('data/world/city_layout.json', (raw) => cityLayoutSchema.parse(raw));
  return layoutCache;
}

export function founderNeeds(): FounderNeedsData {
  needsCache ??= load('data/world/founder_needs.json', (raw) => founderNeedsSchema.parse(raw));
  return needsCache;
}

export function socialRules(): SocialRulesData {
  socialCache ??= load('data/world/social_rules.json', (raw) => socialRulesSchema.parse(raw));
  return socialCache;
}

export function chatFilterWords(): readonly string[] {
  chatCache ??= load('data/world/chat_filter.json', (raw) => chatFilterSchema.parse(raw));
  return chatCache.words;
}

export function placeById(id: string): Place | undefined {
  return cityLayout().places.find((p) => p.id === id);
}

export function homeOfSlot(slot: number): Home {
  const homes = cityLayout().homes;
  return homes.find((h) => h.slot === slot) ?? homes[slot % homes.length]!;
}

export function districtById(id: string): District | undefined {
  return cityLayout().districts.find((d) => d.id === id);
}

/** District containing a point, or "" between districts (roads and avenues). */
export function districtAt(x: number, z: number): string {
  const d = cityLayout().districts.find((r) => x >= r.rect.minX && x <= r.rect.maxX && z >= r.rect.minZ && z <= r.rect.maxZ);
  return d?.id ?? '';
}

/** The place whose radius contains the point (the nearest one when radii overlap), or undefined. */
export function placeAt(x: number, z: number): Place | undefined {
  let best: Place | undefined;
  let bestDist = Infinity;
  for (const p of cityLayout().places) {
    const d = Math.hypot(p.x - x, p.z - z);
    if (d <= p.radius && d < bestDist) {
      best = p;
      bestDist = d;
    }
  }
  return best;
}

/** The place where a command must be given by a human seat, or undefined when the command is not gated. */
export function gatePlaceOf(commandType: string): Place | undefined {
  return cityLayout().places.find((p) => (p.gatedCommands as readonly string[]).includes(commandType));
}

export function inBounds(x: number, z: number): boolean {
  const b = cityLayout().bounds;
  return x >= b.minX && x <= b.maxX && z >= b.minZ && z <= b.maxZ;
}
