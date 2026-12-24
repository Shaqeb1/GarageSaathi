import type { Hono } from 'hono';
import { resolveReadShopScope } from './lib/auth.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };

export function registerCustomerDuplicateRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/customer-duplicates', async c => {
    const actor = c.get('actor');
    if (actor.role !== 'OWNER_ADMIN') {
      return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can review customer duplicate suggestions.');
    }
    const requested = c.req.query('shop_id') ?? 'all';
    const scope = resolveReadShopScope(actor, requested);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const rawLimit = Number(c.req.query('limit') ?? '50');
    const rawOffset = Number(c.req.query('offset') ?? '0');
    if (!Number.isInteger(rawLimit) || rawLimit < 1 || rawLimit > 100 ||
        !Number.isInteger(rawOffset) || rawOffset < 0 || rawOffset > 500) {
      return jsonError(c, 400, 'VALIDATION_ERROR', 'Use a page size from 1 to 100 and an offset from 0 to 500.');
    }
    const shopId = scope.shopId;
    const { results } = await c.env.DB.prepare(`
      WITH scoped_customers AS (
        SELECT DISTINCT c.id, c.name,
          CASE WHEN ?1 IS NULL THEN (
            SELECT cc.phone_last4 FROM customer_contacts cc
            WHERE cc.customer_id = c.id AND cc.phone_number IS NOT NULL
            ORDER BY cc.updated_at DESC, cc.shop_id ASC LIMIT 1
          ) ELSE (
            SELECT cc.phone_last4 FROM customer_contacts cc
            WHERE cc.customer_id = c.id AND cc.shop_id = ?1 AND cc.phone_number IS NOT NULL LIMIT 1
          ) END AS phone_last4
        FROM customers c JOIN job_cards j ON j.customer_id = c.id
        WHERE (?1 IS NULL OR j.shop_id = ?1)
      ), pairs AS (
        SELECT a.id AS left_id, a.name AS left_name, a.phone_last4 AS left_last4,
          b.id AS right_id, b.name AS right_name, b.phone_last4 AS right_last4,
          CASE WHEN lower(trim(a.name)) = lower(trim(b.name)) AND trim(a.name) <> ''
              AND lower(trim(a.name)) NOT IN ('walk-in customer', 'walk in customer')
            THEN CASE WHEN a.phone_last4 IS NOT NULL AND a.phone_last4 = b.phone_last4
              THEN 'EXACT_NAME_AND_LAST4' ELSE 'EXACT_NAME' END
            ELSE 'SAME_LAST4' END AS match_reason
        FROM scoped_customers a JOIN scoped_customers b ON a.id < b.id
          AND ((lower(trim(a.name)) = lower(trim(b.name)) AND trim(a.name) <> ''
                AND lower(trim(a.name)) NOT IN ('walk-in customer', 'walk in customer'))
            OR (a.phone_last4 IS NOT NULL AND a.phone_last4 = b.phone_last4))
      )
      SELECT left_id AS leftId, left_name AS leftName, left_last4 AS leftPhoneLast4,
        right_id AS rightId, right_name AS rightName, right_last4 AS rightPhoneLast4,
        match_reason AS matchReason
      FROM pairs ORDER BY lower(left_name), lower(right_name), left_id, right_id
      LIMIT ?2 OFFSET ?3
    `).bind(shopId, rawLimit + 1, rawOffset).all<Record<string, unknown>>();
    const hasMore = results.length > rawLimit;
    return jsonSuccess(c, {
      suggestions: results.slice(0, rawLimit),
      pagination: { limit: rawLimit, offset: rawOffset, hasMore, maximumOffset: 500 },
      meta: { reviewRequired: true, automaticMerge: false },
    });
  });


}
