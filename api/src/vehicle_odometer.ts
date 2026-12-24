import type { Hono } from 'hono';
import { resolveReadShopScope } from './lib/auth.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };

/** Read-only vehicle mileage timeline. Every row is filtered through the
 * caller's branch scope, while owners may request all-branch history. */
export function registerVehicleOdometerRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/vehicles/:id/odometer-history', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shopId'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const vehicleId = c.req.param('id');
    const offset = Math.max(0, Math.min(1_000_000, Number.parseInt(c.req.query('offset') ?? c.req.query('visitOffset') ?? '0', 10) || 0));
    const limit = Math.max(1, Math.min(200, Number.parseInt(c.req.query('limit') ?? c.req.query('visitLimit') ?? '100', 10) || 100));
    const correctionOffset = Math.max(0, Math.min(1_000_000, Number.parseInt(c.req.query('correctionOffset') ?? '0', 10) || 0));
    const correctionLimit = Math.max(1, Math.min(200, Number.parseInt(c.req.query('correctionLimit') ?? '100', 10) || 100));
    const visible = await c.env.DB.prepare(`SELECT id FROM vehicles v WHERE v.id = ? AND EXISTS
      (SELECT 1 FROM job_cards j WHERE j.vehicle_id = v.id AND (? IS NULL OR j.shop_id = ?))`)
      .bind(vehicleId, scope.shopId, scope.shopId).first();
    if (!visible) return jsonError(c, 404, 'NOT_FOUND', 'Vehicle is not available in this branch directory.');
    const { results } = await c.env.DB.prepare(`SELECT h.id, h.vehicle_id AS vehicleId, h.shop_id AS shopId,
      s.name AS shopName, h.job_id AS jobId, j.job_number AS jobNumber, h.odometer_km AS odometerKm,
      h.source, h.note, h.recorded_at AS recordedAt, u.display_name AS recordedBy
      FROM vehicle_odometer_history h JOIN shops s ON s.id = h.shop_id
      JOIN users_profiles u ON u.id = h.recorded_by LEFT JOIN job_cards j ON j.id = h.job_id
      WHERE h.vehicle_id = ? AND (? IS NULL OR h.shop_id = ?)
      ORDER BY h.recorded_at DESC, h.id DESC LIMIT ? OFFSET ?`)
      .bind(vehicleId, scope.shopId, scope.shopId, limit + 1, offset).all();
    const corrections = await c.env.DB.prepare(`SELECT id, previous_odometer_km AS previousOdometerKm,
      corrected_odometer_km AS correctedOdometerKm, reason, recorded_at AS recordedAt,
      u.display_name AS recordedBy, s.name AS shopName
      FROM vehicle_odometer_corrections h JOIN shops s ON s.id=h.shop_id
      JOIN users_profiles u ON u.id=h.recorded_by
      WHERE h.vehicle_id=? AND (? IS NULL OR h.shop_id=?)
      ORDER BY h.recorded_at DESC,h.id DESC LIMIT ? OFFSET ?`)
      .bind(vehicleId, scope.shopId, scope.shopId, correctionLimit + 1, correctionOffset).all();
    const history = results.slice(0, limit);
    return jsonSuccess(c, {
      history,
      corrections: corrections.results.slice(0, correctionLimit),
      page: { limit, offset, hasMore: results.length > limit },
      correctionsPage: { limit: correctionLimit, offset: correctionOffset, hasMore: corrections.results.length > correctionLimit },
    });
  });
}
