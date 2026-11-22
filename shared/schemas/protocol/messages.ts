import { z } from 'zod';
import { COMMAND_TYPES } from '../../constants/command-types.ts';

/**
 * WebSocket protocol v1 (docs/MULTIPLAYER.md). Every frame is an envelope
 * `{ v: 1, type, seq, payload }`; `seq` counts frames per connection and per direction from 1.
 * Client payloads are validated here; unknown types and extra fields are rejected.
 */
export const PROTOCOL_VERSION = 1;

/** Frame limits and heartbeat timing, kept in one place so server and tests agree. */
export const PROTOCOL_LIMITS = {
  maxClientFrameBytes: 16 * 1024,
  maxServerFrameBytes: 1024 * 1024,
  helloTimeoutMs: 10_000,
  pingIntervalMs: 15_000,
  silenceTimeoutMs: 45_000,
  connectionBurst: 30,
  connectionPerSecond: 10,
  commandBurst: 5,
  commandPerSecond: 5,
} as const;

export const CLIENT_MESSAGE_TYPES = ['hello', 'join_season', 'command', 'ping', 'resync'] as const;
export type ClientMessageType = (typeof CLIENT_MESSAGE_TYPES)[number];

export const SERVER_MESSAGE_TYPES = ['welcome', 'season_snapshot', 'tick_update', 'command_result', 'notification', 'season_status', 'error', 'pong'] as const;
export type ServerMessageType = (typeof SERVER_MESSAGE_TYPES)[number];

/** Stable protocol error codes (append only). */
export const PROTOCOL_ERROR_CODES = [
  'MALFORMED_MESSAGE',
  'UNSUPPORTED_VERSION',
  'MESSAGE_TOO_LARGE',
  'NOT_AUTHENTICATED',
  'RATE_LIMITED',
  'SESSION_REPLACED',
  'SERVER_RESTARTING',
  'INVALID_PAYLOAD',
  'SEASON_NOT_FOUND',
  'INTERNAL_ERROR',
] as const;
export type ProtocolErrorCode = (typeof PROTOCOL_ERROR_CODES)[number];

const commandId = z.string().min(8).max(64).regex(/^[A-Za-z0-9._-]+$/);

export const helloPayloadSchema = z.strictObject({
  sessionToken: z.string().min(1).max(200),
  clientVersion: z.string().min(1).max(40),
  resume: z.strictObject({ seasonId: z.string().max(64), lastTick: z.int().min(0) }).optional(),
});

export const joinSeasonPayloadSchema = z.strictObject({ seasonId: z.string().min(1).max(64) });

export const commandPayloadSchema = z.strictObject({
  commandId,
  type: z.enum(COMMAND_TYPES),
  payload: z.record(z.string(), z.unknown()),
});

export const pingPayloadSchema = z.strictObject({ clientTime: z.int().min(0) });

export const resyncPayloadSchema = z.strictObject({ seasonId: z.string().min(1).max(64) });

const payloadSchemas = {
  hello: helloPayloadSchema,
  join_season: joinSeasonPayloadSchema,
  command: commandPayloadSchema,
  ping: pingPayloadSchema,
  resync: resyncPayloadSchema,
} as const;

export interface ClientMessageMap {
  hello: z.infer<typeof helloPayloadSchema>;
  join_season: z.infer<typeof joinSeasonPayloadSchema>;
  command: z.infer<typeof commandPayloadSchema>;
  ping: z.infer<typeof pingPayloadSchema>;
  resync: z.infer<typeof resyncPayloadSchema>;
}

export type ClientMessage = {
  [K in ClientMessageType]: { readonly type: K; readonly seq: number; readonly payload: ClientMessageMap[K] };
}[ClientMessageType];

export type DecodeResult =
  | { readonly ok: true; readonly message: ClientMessage }
  | { readonly ok: false; readonly code: 'MALFORMED_MESSAGE' | 'UNSUPPORTED_VERSION' | 'INVALID_PAYLOAD'; readonly message: string; readonly seq: number | undefined };

const envelopeSchema = z.object({ v: z.unknown(), type: z.string(), seq: z.int().min(1), payload: z.unknown() });

/** Decodes one client text frame: JSON, envelope, version, payload schema. Never throws. */
export function decodeClientFrame(text: string): DecodeResult {
  let json: unknown;
  try {
    json = JSON.parse(text);
  } catch {
    return { ok: false, code: 'MALFORMED_MESSAGE', message: 'Frame is not valid JSON', seq: undefined };
  }
  const envelope = envelopeSchema.safeParse(json);
  if (!envelope.success) return { ok: false, code: 'MALFORMED_MESSAGE', message: 'Frame is not a valid envelope', seq: undefined };
  const { v, type, seq, payload } = envelope.data;
  if (v !== PROTOCOL_VERSION) return { ok: false, code: 'UNSUPPORTED_VERSION', message: `Protocol version ${PROTOCOL_VERSION} is required`, seq };
  if (!(CLIENT_MESSAGE_TYPES as readonly string[]).includes(type)) return { ok: false, code: 'MALFORMED_MESSAGE', message: `Unknown message type ${type}`, seq };
  const schema = payloadSchemas[type as ClientMessageType];
  const parsed = schema.safeParse(payload);
  if (!parsed.success) return { ok: false, code: 'INVALID_PAYLOAD', message: `Invalid ${type} payload`, seq };
  return { ok: true, message: { type, seq, payload: parsed.data } as ClientMessage };
}
