export interface AuditLogInput {
  requestId: string;
  shopId: string | null;
  actorUserId: string;
  action: string;
  entityType: string;
  entityId: string;
  payload?: Record<string, unknown>;
  createdAt: string;
}

const REDACTED_KEYS = new Set([
  'authorization',
  'token',
  'idtoken',
  'password',
  'phone',
  'mobile',
  'email',
  'aadhaar',
]);

export function sanitizeForLog(value: unknown): unknown {
  if (Array.isArray(value)) {
    return value.map(sanitizeForLog);
  }
  if (value && typeof value === 'object') {
    const out: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(value)) {
      if (REDACTED_KEYS.has(k.toLowerCase())) {
        out[k] = '[REDACTED]';
      } else {
        out[k] = sanitizeForLog(v);
      }
    }
    return out;
  }
  return value;
}

export function logStructured(level: 'info' | 'warn' | 'error', event: Record<string, unknown>): void {
  const safeEvent = sanitizeForLog({
    level,
    ts: new Date().toISOString(),
    ...event,
  });
  // Routine logs never include personal data or auth credentials.
  console.log(JSON.stringify(safeEvent));
}
