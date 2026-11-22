import { z } from 'zod';
import { COMMAND_TYPES } from '../../constants/command-types.ts';
import { idSchema, schemaVersionSchema } from './common.ts';

/**
 * City layout contract (round 4): districts, homes with desk and bed, places with the commands they
 * gate, taxi stands and movement limits. Metres, x east, z south, yaw in degrees. The file is shared
 * with the client (identical copy in client/data/city_layout.json).
 */
const point = z.strictObject({ x: z.number(), z: z.number() });
const rect = z
  .strictObject({ minX: z.number(), maxX: z.number(), minZ: z.number(), maxZ: z.number() })
  .refine((r) => r.minX < r.maxX && r.minZ < r.maxZ, { message: 'min must be below max' });

export const districtSchema = z.strictObject({
  id: idSchema,
  name: z.string().min(1).max(60),
  rect,
  color: z.string().regex(/^#[0-9A-Fa-f]{6}$/),
  description: z.string().min(1).max(300),
});

export const homeSchema = z.strictObject({
  slot: z.int().min(0).max(31),
  x: z.number(),
  z: z.number(),
  yawDeg: z.number(),
  desk: point,
  bed: point,
  door: point,
});

export const placeSchema = z.strictObject({
  id: idSchema,
  kind: idSchema,
  district: idSchema,
  x: z.number(),
  z: z.number(),
  radius: z.number().positive().max(50),
  label: z.string().min(1).max(60),
  gatedCommands: z.array(z.enum(COMMAND_TYPES)),
});

export const taxiStandSchema = z.strictObject({ id: idSchema, district: idSchema, x: z.number(), z: z.number() });

export const movementSchema = z.strictObject({
  walkSpeed: z.number().positive(),
  runSpeed: z.number().positive(),
  scooterSpeed: z.number().positive(),
  toleranceFactor: z.number().min(1).max(3),
  interactRadius: z.number().positive(),
  chatRadius: z.number().positive(),
});

export const cityLayoutSchema = z
  .strictObject({
    schemaVersion: schemaVersionSchema,
    _note: z.string().optional(),
    bounds: rect,
    districts: z.array(districtSchema).min(1),
    homes: z.array(homeSchema).min(1),
    places: z.array(placeSchema).min(1),
    taxiStands: z.array(taxiStandSchema).min(2),
    movement: movementSchema,
  })
  .superRefine((file, ctx) => {
    const districts = new Set(file.districts.map((d) => d.id));
    const unique = (label: string, ids: readonly (string | number)[]) => {
      if (new Set(ids).size !== ids.length) ctx.addIssue({ code: 'custom', message: `${label} must be unique` });
    };
    unique('district ids', file.districts.map((d) => d.id));
    unique('home slots', file.homes.map((h) => h.slot));
    unique('place ids', file.places.map((p) => p.id));
    unique('taxi stand ids', file.taxiStands.map((t) => t.id));
    for (const p of [...file.places, ...file.taxiStands]) {
      if (!districts.has(p.district)) ctx.addIssue({ code: 'custom', message: `${p.id}: unknown district ${p.district}` });
    }
    unique('gated commands (a command is gated at one place)', file.places.flatMap((p) => p.gatedCommands));
  });
export type CityLayout = z.infer<typeof cityLayoutSchema>;
