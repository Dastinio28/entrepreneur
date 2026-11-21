import { z } from 'zod';
import { SEASON_PRESET_IDS } from '../../constants/catalog-ids.ts';
import { descriptionSchema, nameSchema, positiveIntSchema, schemaVersionSchema } from './common.ts';

export const seasonPresetSchema = z.strictObject({
  id: z.enum(SEASON_PRESET_IDS),
  name: nameSchema,
  description: descriptionSchema,
  /** Real milliseconds per tick (one game hour). Null for presets without a wall clock. */
  msPerTick: positiveIntSchema.nullable(),
  durationMonths: positiveIntSchema.max(60),
  maxParticipants: z.int().min(2).max(32),
});
export type SeasonPreset = z.infer<typeof seasonPresetSchema>;

export const seasonPresetsSchema = z
  .strictObject({
    schemaVersion: schemaVersionSchema,
    presets: z.array(seasonPresetSchema).length(SEASON_PRESET_IDS.length),
  })
  .superRefine((file, ctx) => {
    const ids = file.presets.map((p) => p.id);
    if (new Set(ids).size !== ids.length) {
      ctx.addIssue({ code: 'custom', message: 'preset ids must be unique' });
    }
  });
export type SeasonPresets = z.infer<typeof seasonPresetsSchema>;
