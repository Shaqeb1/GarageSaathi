export async function hashRequestBody(raw: string): Promise<string> {
  const bytes = new TextEncoder().encode(raw);
  const digest = await crypto.subtle.digest('SHA-256', bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

export interface StoredIdempotencyRecord {
  id: string;
  request_hash: string;
  response_status: number;
  response_body: string;
}

export async function findIdempotencyRecord(
  db: D1Database,
  idempotencyKey: string,
  actorUserId: string,
  routeKey: string,
): Promise<StoredIdempotencyRecord | null> {
  return db
    .prepare(
      'SELECT id, request_hash, response_status, response_body FROM idempotency_keys WHERE idempotency_key = ? AND actor_user_id = ? AND route_key = ?',
    )
    .bind(idempotencyKey, actorUserId, routeKey)
    .first<StoredIdempotencyRecord>();
}
