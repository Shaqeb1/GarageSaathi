import type { Context, Hono } from 'hono';
import { resolveReadShopScope } from './lib/auth.js';
import { normalizeRegistration } from './lib/date.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Api = Hono<{ Bindings: Env; Variables: AppVariables }>;

function directoryScope(c: Context<{ Bindings: Env; Variables: AppVariables }>, requested?: string) {
  const scope = resolveReadShopScope(c.get('actor'), requested);
  if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
  return scope;
}

function limitValue(raw?: string): number {
  const value = Number(raw || 50);
  return Number.isInteger(value) && value > 0 ? Math.min(value, 100) : 50;
}

function offsetValue(raw?: string): number {
  const value = Number(raw || 0);
  return Number.isSafeInteger(value) && value >= 0 ? Math.min(value, 1_000_000) : 0;
}

export function registerDirectoryRoutes(app: Api) {
  app.get('/api/v1/customers', async (c) => {
    const scope = directoryScope(c, c.req.query('shopId'));
    if ('status' in scope) return scope;
    const rawQuery = (c.req.query('q') || '').trim();
    const q = rawQuery.toUpperCase();
    const plateQuery = normalizeRegistration(rawQuery);
    const platePattern = rawQuery && !plateQuery ? '\0' : `%${plateQuery}%`;
    const limit = limitValue(c.req.query('limit'));
    const offset = offsetValue(c.req.query('offset'));
    const args: (string | number | null)[] = [scope.shopId, scope.shopId,
      `%${q}%`, /^\d{4}$/.test(q) ? q : '\0', platePattern,
      limit + 1, offset];
    const { results } = await c.env.DB.prepare(
      `WITH scoped_jobs AS (
         SELECT id,vehicle_id,customer_id,business_date FROM job_cards
         WHERE (? IS NULL OR shop_id=?)
       )
       SELECT cu.id, cu.name, COALESCE(cc.phone_last4, cu.phone_last4) AS phoneLast4, cu.profile_revision AS profileRevision,
        (SELECT COUNT(*) FROM (
          SELECT DISTINCT history.vehicle_id FROM scoped_jobs history WHERE history.customer_id=cu.id
          UNION
          SELECT current_vehicle.id FROM vehicles current_vehicle
            WHERE current_vehicle.customer_id=cu.id AND EXISTS (
              SELECT 1 FROM scoped_jobs current_visit WHERE current_visit.vehicle_id=current_vehicle.id
            )
        )) AS vehicleCount,
        COUNT(DISTINCT j.id) AS totalVisits, MAX(j.business_date) AS lastVisitDate
       FROM customers cu LEFT JOIN scoped_jobs j ON j.customer_id=cu.id
       LEFT JOIN customer_contacts cc ON cc.customer_id=cu.id AND cc.shop_id=?1
       WHERE (j.id IS NOT NULL OR EXISTS (
         SELECT 1 FROM vehicles current_vehicle WHERE current_vehicle.customer_id=cu.id
           AND EXISTS (SELECT 1 FROM scoped_jobs current_visit WHERE current_visit.vehicle_id=current_vehicle.id)
       ))
       AND (UPPER(cu.name) LIKE ? OR COALESCE(cc.phone_last4, cu.phone_last4) = ? OR EXISTS (
         SELECT 1 FROM vehicles match_vehicle
         WHERE match_vehicle.registration_normalized LIKE ?
           AND EXISTS (SELECT 1 FROM scoped_jobs visible_visit WHERE visible_visit.vehicle_id=match_vehicle.id)
           AND (match_vehicle.customer_id=cu.id OR EXISTS (
             SELECT 1 FROM scoped_jobs historical_visit
             WHERE historical_visit.customer_id=cu.id AND historical_visit.vehicle_id=match_vehicle.id
           ))
       ))
       GROUP BY cu.id ORDER BY lastVisitDate DESC, cu.name COLLATE NOCASE, cu.id LIMIT ? OFFSET ?`,
    ).bind(...args).all();
    return jsonSuccess(c, { customers: results.slice(0, limit), page: { limit, offset, hasMore: results.length > limit } });
  });

  app.get('/api/v1/customers/:id', async (c) => {
    const scope = directoryScope(c, c.req.query('shopId'));
    if ('status' in scope) return scope;
    const customer = await c.env.DB.prepare(
      `WITH scoped_jobs AS (
         SELECT id,vehicle_id,customer_id FROM job_cards WHERE (? IS NULL OR shop_id=?)
       )
       SELECT cu.id, cu.name, COALESCE(cc.phone_last4, cu.phone_last4) AS phoneLast4, cu.profile_revision AS profileRevision
       FROM customers cu LEFT JOIN customer_contacts cc ON cc.customer_id=cu.id AND cc.shop_id=?1
       WHERE cu.id=? AND (
         EXISTS (SELECT 1 FROM scoped_jobs history WHERE history.customer_id=cu.id)
         OR EXISTS (SELECT 1 FROM vehicles current_vehicle WHERE current_vehicle.customer_id=cu.id
           AND EXISTS (SELECT 1 FROM scoped_jobs current_visit WHERE current_visit.vehicle_id=current_vehicle.id))
       )`,
    ).bind(scope.shopId, scope.shopId, c.req.param('id')).first();
    if (!customer) return jsonError(c, 404, 'NOT_FOUND', 'Customer not found.');
    const vehicles = await c.env.DB.prepare(
      `WITH scoped_jobs AS (
         SELECT id,vehicle_id,customer_id,business_date FROM job_cards WHERE (? IS NULL OR shop_id=?)
       )
       SELECT v.id, v.registration_display AS registrationDisplay, v.make_model AS makeModel, v.profile_revision AS profileRevision,
        v.segment, v.fuel_type AS fuelType, v.transmission, v.last_odometer_km AS lastOdometerKm,
        (v.customer_id=?) AS isCurrentOwner, owner.name AS currentOwnerName,
        COUNT(DISTINCT visits.id) AS totalVisits, MAX(visits.business_date) AS lastVisitDate
       FROM vehicles v JOIN customers owner ON owner.id=v.customer_id
       LEFT JOIN scoped_jobs visits ON visits.vehicle_id=v.id
       WHERE (v.customer_id=? OR EXISTS (
         SELECT 1 FROM scoped_jobs historical WHERE historical.customer_id=? AND historical.vehicle_id=v.id
       )) AND EXISTS (SELECT 1 FROM scoped_jobs visible WHERE visible.vehicle_id=v.id)
       GROUP BY v.id ORDER BY lastVisitDate DESC, v.registration_normalized, v.id`,
    ).bind(scope.shopId, scope.shopId, c.req.param('id'), c.req.param('id'), c.req.param('id')).all();
    return jsonSuccess(c, { customer: { ...customer, vehicles: vehicles.results } });
  });

  app.get('/api/v1/vehicles', async (c) => {
    const scope = directoryScope(c, c.req.query('shopId'));
    if ('status' in scope) return scope;
    const rawQuery = (c.req.query('q') || '').trim();
    const q = rawQuery.toUpperCase();
    const plateQuery = normalizeRegistration(rawQuery);
    const branchSql = scope.mode === 'single' ? 'AND j.shop_id = ?' : '';
    const platePattern = rawQuery && !plateQuery ? '\0' : `%${plateQuery}%`;
    const limit = limitValue(c.req.query('limit'));
    const offset = offsetValue(c.req.query('offset'));
    const args: (string | number | null)[] = [scope.shopId, platePattern, `%${q}%`, `%${q}%`,
      /^\d{4}$/.test(q) ? q : '\0'];
    if (scope.mode === 'single') args.push(scope.shopId!);
    args.push(limit + 1, offset);
    const { results } = await c.env.DB.prepare(
      `SELECT v.id, v.registration_display AS registrationDisplay, v.make_model AS makeModel, v.profile_revision AS profileRevision,
        v.segment, v.fuel_type AS fuelType, v.transmission, v.last_odometer_km AS lastOdometerKm,
        cu.id AS customerId, cu.name AS customerName, COALESCE(cc.phone_last4, cu.phone_last4) AS phoneLast4,
        COUNT(j.id) AS totalVisits,
        MAX(j.business_date) AS lastVisitDate
       FROM vehicles v JOIN customers cu ON cu.id = v.customer_id JOIN job_cards j ON j.vehicle_id = v.id
       LEFT JOIN customer_contacts cc ON cc.customer_id=cu.id AND cc.shop_id=?
       WHERE (v.registration_normalized LIKE ? OR UPPER(v.make_model) LIKE ? OR UPPER(cu.name) LIKE ?
         OR COALESCE(cc.phone_last4,cu.phone_last4)=?) ${branchSql}
       GROUP BY v.id ORDER BY lastVisitDate DESC, v.created_at DESC, v.id LIMIT ? OFFSET ?`,
    ).bind(...args).all();
    return jsonSuccess(c, { vehicles: results.slice(0, limit), page: { limit, offset, hasMore: results.length > limit } });
  });

  app.get('/api/v1/vehicles/:id', async (c) => {
    const scope = directoryScope(c, c.req.query('shopId'));
    if ('status' in scope) return scope;
    const branchSql = scope.mode === 'single' ? 'AND j.shop_id = ?' : '';
    const bind = scope.mode === 'single' ? [c.req.param('id'), scope.shopId!] : [c.req.param('id')];
    const visitLimit = limitValue(c.req.query('visitLimit'));
    const visitOffset = offsetValue(c.req.query('visitOffset'));
    const vehicle = await c.env.DB.prepare(
      `SELECT v.id, v.registration_display AS registrationDisplay, v.make_model AS makeModel, v.profile_revision AS profileRevision,
        v.segment, v.fuel_type AS fuelType, v.transmission, v.last_odometer_km AS lastOdometerKm,
        cu.id AS customerId, cu.name AS customerName, COALESCE(cc.phone_last4, cu.phone_last4) AS phoneLast4,
        COUNT(j.id) AS totalVisits,
        MAX(j.business_date) AS lastVisitDate
       FROM vehicles v JOIN customers cu ON cu.id = v.customer_id JOIN job_cards j ON j.vehicle_id = v.id
       LEFT JOIN customer_contacts cc ON cc.customer_id=cu.id AND cc.shop_id=?
       WHERE v.id = ? ${branchSql} GROUP BY v.id`,
    ).bind(scope.shopId, ...bind).first();
    if (!vehicle) return jsonError(c, 404, 'NOT_FOUND', 'Vehicle not found.');
    const visits = await c.env.DB.prepare(
      `SELECT j.id AS jobId, j.job_number AS jobNumber, j.shop_id AS shopId, s.name AS shopName,
        j.business_date AS businessDate, j.stage, j.complaint_summary AS complaintSummary,
        j.odometer_km AS odometerKm, j.customer_id AS customerId,
        COALESCE(j.customer_name_snapshot, cu.name) AS customerName,
        i.total_paise AS invoicePaise, i.description AS invoiceDescription
       FROM job_cards j JOIN shops s ON s.id = j.shop_id
       JOIN customers cu ON cu.id=j.customer_id
       LEFT JOIN invoices i ON i.job_id=j.id AND i.shop_id=j.shop_id
       WHERE j.vehicle_id = ? ${branchSql} ORDER BY j.business_date DESC, j.created_at DESC, j.id LIMIT ? OFFSET ?`,
    ).bind(...bind, visitLimit + 1, visitOffset).all();
    return jsonSuccess(c, { vehicle: { ...vehicle, visits: visits.results.slice(0, visitLimit),
      visitsPage: { limit: visitLimit, offset: visitOffset, hasMore: visits.results.length > visitLimit } } });
  });
}
