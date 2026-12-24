import type { Context, Hono } from 'hono';
import { z } from 'zod';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { normalizeRegistration, nowUtcIso } from './lib/date.js';
import { findIdempotencyRecord, hashRequestBody } from './lib/idempotency.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
type FleetContext = Context<Bindings>;
const createSchema = z.object({
  shopId: z.string().trim().min(1), name: z.string().trim().min(2).max(100),
  contactName: z.string().trim().min(2).max(100),
  phone: z.string().trim().max(20).optional().default('').refine(value => !value ||
    (/^\+?[0-9 ()-]{7,20}$/.test(value) && value.replace(/\D/g, '').length >= 7), 'Enter a valid contact phone number.'),
  vehicleRegistrations: z.array(z.string().trim().min(4).max(18).regex(/^[A-Za-z0-9 ]+$/)).max(50).default([]),
});
const linkSchema = z.object({ registration: z.string().trim().min(4).max(18).regex(/^[A-Za-z0-9 ]+$/) });
const unlinkSchema = z.object({ reason: z.string().trim().min(1).max(300) });
const contactSchema = z.object({
  contactName: z.string().trim().min(2).max(100), roleTitle: z.string().trim().max(80).default(''),
  phone: z.string().trim().max(20).default('').refine(value => !value ||
    (/^\+?[0-9 ()-]{7,20}$/.test(value) && value.replace(/\D/g, '').length >= 7), 'Enter a valid contact phone number.'),
  canAuthorizeWork: z.boolean().default(false), authorizationNote: z.string().trim().max(300).default(''),
}).refine(value => !value.canAuthorizeWork || value.authorizationNote.length > 0,
  { path: ['authorizationNote'], message: 'Record how work authorization was confirmed.' });
const updateContactSchema = contactSchema.safeExtend({
  expectedRevision: z.number().int().nonnegative(), active: z.boolean(),
});
const profileSchema = z.object({
  name: z.string().trim().min(2).max(100), contactName: z.string().trim().min(2).max(100),
  phone: z.string().trim().max(20).default('').refine(value => !value ||
    (/^\+?[0-9 ()-]{7,20}$/.test(value) && value.replace(/\D/g, '').length >= 7), 'Enter a valid contact phone number.'),
  reason: z.string().trim().min(1).max(300), expectedRevision: z.number().int().nonnegative(),
});
const manualNoteSchema = z.object({
  category: z.enum(['COMMERCIAL_TERMS', 'INVOICE_RESPONSIBILITY']),
  note: z.string().trim().min(1).max(1000),
});
const manualNoteVoidSchema = z.object({ reason: z.string().trim().min(1).max(500) });
const selectFleet = `SELECT id, shop_id AS shopId, name, contact_name AS contactName, phone,
  profile_revision AS profileRevision, created_at AS createdAt FROM fleet_accounts`;

async function replay(c: FleetContext, key: string, route: string, hash: string) {
  const prior = await findIdempotencyRecord(c.env.DB, key, c.get('actor').id, route);
  if (!prior) return null;
  if (prior.request_hash !== hash) return jsonError(c, 409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');
  return new Response(prior.response_body, { status: prior.response_status,
    headers: { 'content-type': 'application/json; charset=UTF-8', 'x-idempotent-replay': 'true' } });
}

export function registerFleetRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/fleets/:id/manual-notes', async c => {
    const fleet = await c.env.DB.prepare('SELECT id, shop_id AS shopId FROM fleet_accounts WHERE id=?')
      .bind(c.req.param('id')).first<{id:string;shopId:string}>();
    if (!fleet) return jsonError(c, 404, 'NOT_FOUND', 'Fleet account not found.');
    const scope = resolveReadShopScope(c.get('actor'), fleet.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT n.id,n.category,n.action,n.reverses_id AS reversesId,
      n.note,n.created_at AS createdAt,u.display_name AS createdByName,
      v.id AS voidId,v.note AS voidReason,v.created_at AS voidAt,vu.display_name AS voidByName
      FROM fleet_account_manual_notes n JOIN users_profiles u ON u.id=n.created_by
      LEFT JOIN fleet_account_manual_notes v ON v.reverses_id=n.id AND v.action='VOID'
      LEFT JOIN users_profiles vu ON vu.id=v.created_by
      WHERE n.fleet_account_id=? AND n.shop_id=? AND n.action='RECORD'
      ORDER BY n.created_at DESC,n.id DESC LIMIT 200`)
      .bind(fleet.id, fleet.shopId).all();
    return jsonSuccess(c, { notes: results });
  });

  app.post('/api/v1/fleets/:id/manual-notes', async c => {
    const key = c.req.header('idempotency-key')?.trim();
    if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    const raw = await c.req.text(); let body: unknown;
    try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a manual fleet note.'); }
    const parsed = manualNoteSchema.safeParse(body);
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose a note category and enter the manual note.');
    const fleet = await c.env.DB.prepare('SELECT id, shop_id AS shopId FROM fleet_accounts WHERE id=?')
      .bind(c.req.param('id')).first<{id:string;shopId:string}>();
    if (!fleet) return jsonError(c, 404, 'NOT_FOUND', 'Fleet account not found.');
    const scope = resolveWriteShopScope(c.get('actor'), fleet.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const route = `${c.req.method}:${c.req.path}`, hash = await hashRequestBody(raw);
    const prior = await replay(c, key, route, hash); if (prior) return prior;
    const id = crypto.randomUUID(), at = nowUtcIso();
    const responseBody = JSON.stringify({ data: { note: { id, fleetId: fleet.id, shopId: scope.shopId,
      category: parsed.data.category, action: 'RECORD', note: parsed.data.note, createdAt: at,
      createdBy: c.get('actor').id } }, meta: { requestId: c.get('requestId') } });
    try {
      await c.env.DB.batch([
        c.env.DB.prepare(`INSERT INTO fleet_account_manual_notes
          (id,fleet_account_id,shop_id,category,action,reverses_id,note,created_at,created_by)
          VALUES (?,?,?,?,'RECORD',NULL,?,?,?)`).bind(id, fleet.id, scope.shopId, parsed.data.category,
            parsed.data.note, at, c.get('actor').id),
        c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,payload_json,created_at)
          VALUES (?,?,?,?,'RECORD','fleet_manual_note',?,?,?)`).bind(crypto.randomUUID(), c.get('requestId'),
            scope.shopId, c.get('actor').id, id, JSON.stringify({ fleetId: fleet.id, category: parsed.data.category }), at),
        c.env.DB.prepare(`INSERT INTO idempotency_keys
          (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
          VALUES (?,?,?,?,?,201,?,?)`).bind(crypto.randomUUID(), key, c.get('actor').id, route, hash, responseBody, at),
      ]);
    } catch (error) {
      const raced = await replay(c, key, route, hash); if (raced) return raced;
      throw error;
    }
    return (await replay(c, key, route, hash))!;
  });

  app.post('/api/v1/fleets/:id/manual-notes/:noteId/void', async c => {
    const key = c.req.header('idempotency-key')?.trim();
    if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    const raw = await c.req.text(); let body: unknown;
    try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a reason for the correction.'); }
    const parsed = manualNoteVoidSchema.safeParse(body);
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a reason for the correction.');
    const fleet = await c.env.DB.prepare('SELECT id, shop_id AS shopId FROM fleet_accounts WHERE id=?')
      .bind(c.req.param('id')).first<{id:string;shopId:string}>();
    if (!fleet) return jsonError(c, 404, 'NOT_FOUND', 'Fleet account not found.');
    const scope = resolveWriteShopScope(c.get('actor'), fleet.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const route = `${c.req.method}:${c.req.path}`, hash = await hashRequestBody(raw);
    const prior = await replay(c, key, route, hash); if (prior) return prior;
    const note = await c.env.DB.prepare(`SELECT id,category FROM fleet_account_manual_notes
      WHERE id=? AND fleet_account_id=? AND shop_id=? AND action='RECORD'`)
      .bind(c.req.param('noteId'), fleet.id, fleet.shopId).first<{id:string;category:string}>();
    if (!note) return jsonError(c, 404, 'NOT_FOUND', 'Manual fleet note not found.');
    const id = crypto.randomUUID(), at = nowUtcIso();
    const responseBody = JSON.stringify({ data: { void: { id, noteId: note.id, reason: parsed.data.reason,
      createdAt: at, createdBy: c.get('actor').id } }, meta: { requestId: c.get('requestId') } });
    try {
      await c.env.DB.batch([
        c.env.DB.prepare(`INSERT INTO fleet_account_manual_notes
          (id,fleet_account_id,shop_id,category,action,reverses_id,note,created_at,created_by)
          VALUES (?,?,?,?,'VOID',?,?,?,?)`).bind(id, fleet.id, scope.shopId, note.category, note.id,
            parsed.data.reason, at, c.get('actor').id),
        c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,payload_json,created_at)
          VALUES (?,?,?,?,'VOID','fleet_manual_note',?,?,?)`).bind(crypto.randomUUID(), c.get('requestId'),
            scope.shopId, c.get('actor').id, note.id, JSON.stringify({ fleetId: fleet.id, voidId: id }), at),
        c.env.DB.prepare(`INSERT INTO idempotency_keys
          (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
          VALUES (?,?,?,?,?,200,?,?)`).bind(crypto.randomUUID(), key, c.get('actor').id, route, hash, responseBody, at),
      ]);
    } catch (error) {
      const raced = await replay(c, key, route, hash); if (raced) return raced;
      if (error instanceof Error && (error.message.includes('FLEET_MANUAL_NOTE_VOID_SCOPE') || error.message.includes('UNIQUE constraint failed: fleet_account_manual_notes.reverses_id')))
        return jsonError(c, 409, 'CONFLICT', 'This manual note has already been corrected. Refresh the history.');
      throw error;
    }
    return (await replay(c, key, route, hash))!;
  });

  app.get('/api/v1/fleets/:id/profile-history', async c => {
    const fleet = await c.env.DB.prepare('SELECT shop_id AS shopId FROM fleet_accounts WHERE id=?')
      .bind(c.req.param('id')).first<{shopId:string}>();
    if (!fleet) return jsonError(c, 404, 'NOT_FOUND', 'Fleet account not found.');
    const scope = resolveReadShopScope(c.get('actor'), fleet.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT e.id, e.revision, e.previous_json AS previousJson,
      e.updated_json AS updatedJson, e.reason, e.created_at AS createdAt, u.display_name AS actorName
      FROM fleet_profile_events e JOIN users_profiles u ON u.id=e.actor_user_id
      WHERE e.fleet_account_id=? AND e.shop_id=? ORDER BY e.revision DESC LIMIT 100`)
      .bind(c.req.param('id'), fleet.shopId).all();
    return jsonSuccess(c, { history: results });
  });

  app.post('/api/v1/fleets/:id/profile', async c => {
    const key = c.req.header('idempotency-key')?.trim();
    if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    const raw = await c.req.text(); let body: unknown;
    try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter valid fleet profile details.'); }
    const parsed = profileSchema.safeParse(body);
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Check the fleet name, contact, phone and reason.');
    const input = parsed.data, fleetId = c.req.param('id');
    const fleet = await c.env.DB.prepare(selectFleet + ' WHERE id=?').bind(fleetId)
      .first<{id:string;shopId:string;name:string;contactName:string;phone:string|null;profileRevision:number}>();
    if (!fleet) return jsonError(c, 404, 'NOT_FOUND', 'Fleet account not found.');
    const scope = resolveWriteShopScope(c.get('actor'), fleet.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const route = `${c.req.method}:${c.req.path}`, hash = await hashRequestBody(raw);
    const prior = await replay(c, key, route, hash); if (prior) return prior;
    if (fleet.profileRevision !== input.expectedRevision)
      return jsonError(c, 409, 'CONFLICT', 'Fleet profile changed. Refresh before saving.');
    const token = crypto.randomUUID(), eventId = crypto.randomUUID(), at = nowUtcIso();
    const before = { name: fleet.name, contactName: fleet.contactName, phone: fleet.phone ?? '' };
    const after = { name: input.name, contactName: input.contactName, phone: input.phone };
    const revision = input.expectedRevision + 1;
    const responseBody = JSON.stringify({ data: { fleet: { id:fleetId, shopId:scope.shopId, ...after, profileRevision:revision } },
      meta: { requestId:c.get('requestId') } });
    try {
      const batch = await c.env.DB.batch([
        c.env.DB.prepare(`UPDATE fleet_accounts SET name=?, contact_name=?, phone=?, profile_revision=profile_revision+1,
          profile_write_token=? WHERE id=? AND shop_id=? AND profile_revision=?`)
          .bind(input.name, input.contactName, input.phone || null, token, fleetId, scope.shopId, input.expectedRevision),
        c.env.DB.prepare(`INSERT INTO fleet_profile_events (id,fleet_account_id,shop_id,revision,previous_json,updated_json,reason,actor_user_id,created_at)
          SELECT ?,?,?,?,?,?,?,?,? FROM fleet_accounts WHERE id=? AND profile_write_token=?`)
          .bind(eventId, fleetId, scope.shopId, revision, JSON.stringify(before), JSON.stringify(after), input.reason, c.get('actor').id, at, fleetId, token),
        c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,payload_json,created_at)
          SELECT ?,?,?,?,'UPDATE','fleet_profile',?,?,? FROM fleet_profile_events WHERE id=?`)
          .bind(crypto.randomUUID(), c.get('requestId'), scope.shopId, c.get('actor').id, fleetId, JSON.stringify({eventId,revision}), at, eventId),
        c.env.DB.prepare(`INSERT INTO idempotency_keys (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
          SELECT ?,?,?,?,?,200,?,? FROM fleet_profile_events WHERE id=?`)
          .bind(crypto.randomUUID(), key, c.get('actor').id, route, hash, responseBody, at, eventId),
      ]);
      if (batch[0]?.meta.changes !== 1) return (await replay(c, key, route, hash)) ?? jsonError(c, 409, 'CONFLICT', 'Fleet profile changed. Refresh before saving.');
    } catch (error) {
      const raced = await replay(c, key, route, hash); if (raced) return raced;
      if (error instanceof Error && error.message.includes('UNIQUE constraint failed: fleet_accounts.shop_id, fleet_accounts.name'))
        return jsonError(c, 409, 'CONFLICT', 'A fleet with this name already exists at the branch.');
      throw error;
    }
    return (await replay(c, key, route, hash))!;
  });

  app.get('/api/v1/fleets', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results: fleets } = await c.env.DB.prepare(selectFleet + ' WHERE (? IS NULL OR shop_id=?) ORDER BY name COLLATE NOCASE')
      .bind(scope.shopId, scope.shopId).all<Record<string, unknown>>();
    const { results: linked } = await c.env.DB.prepare(`SELECT fv.fleet_account_id AS fleetId, fv.id AS linkId, v.id AS vehicleId,
      v.registration_display AS registration, v.make_model AS makeModel, v.segment,
      fv.linked_at AS linkedAt, u.display_name AS linkedByName,
      COUNT(DISTINCT j.id) AS serviceVisits, MAX(j.business_date) AS lastServiceDate
      FROM fleet_account_vehicles fv JOIN vehicles v ON v.id=fv.vehicle_id
      LEFT JOIN users_profiles u ON u.id=fv.linked_by_user_id
      JOIN job_cards j ON j.vehicle_id=v.id AND j.shop_id=fv.shop_id
      WHERE (?1 IS NULL OR fv.shop_id=?1) GROUP BY fv.id ORDER BY v.registration_display`).bind(scope.shopId).all<Record<string, unknown>>();
    const byFleet = new Map<string, Record<string, unknown>[]>();
    for (const row of linked) {
      const items = byFleet.get(row.fleetId as string) ?? [];
      items.push({ id: row.vehicleId, linkId: row.linkId, registration: row.registration, makeModel: row.makeModel,
        segment: row.segment, linkedAt: row.linkedAt, linkedByName: row.linkedByName,
        serviceVisits: row.serviceVisits, lastServiceDate: row.lastServiceDate });
      byFleet.set(row.fleetId as string, items);
    }
    return jsonSuccess(c, { fleets: fleets.map(row => ({ ...row, vehicles: byFleet.get(row.id as string) ?? [] })) });
  });

  app.post('/api/v1/fleets', async c => {
    const key = c.req.header('idempotency-key')?.trim();
    if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    const raw = await c.req.text(); let body: unknown;
    try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter valid fleet details.'); }
    const parsed = createSchema.safeParse(body);
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Check the fleet contact and vehicle details.');
    const input = parsed.data;
    const route = c.req.method + ':' + c.req.path;
    const hash = await hashRequestBody(raw);
    const scope = resolveWriteShopScope(c.get('actor'), input.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const existing = await replay(c, key, route, hash); if (existing) return existing;
    const shop = await c.env.DB.prepare('SELECT id FROM shops WHERE id=? AND is_active=1').bind(scope.shopId).first();
    if (!shop) return jsonError(c, 404, 'NOT_FOUND', 'Branch not found.');

    const normalized = input.vehicleRegistrations.map(normalizeRegistration);
    if (normalized.some((plate, index) => plate.length < 4 || normalized.indexOf(plate) !== index)) {
      return jsonError(c, 400, 'VALIDATION_ERROR', 'Vehicle registrations must be valid and unique.');
    }
    const vehicles: Array<{id:string;registration:string}> = [];
    for (const registration of normalized) {
      const vehicle = await c.env.DB.prepare(`SELECT v.id, v.registration_display AS registration FROM vehicles v
        WHERE v.registration_normalized=? AND EXISTS (SELECT 1 FROM job_cards j WHERE j.vehicle_id=v.id AND j.shop_id=?)`)
        .bind(registration, scope.shopId).first<{id:string;registration:string}>();
      if (!vehicle) return jsonError(c, 400, 'VALIDATION_ERROR', 'Every linked vehicle must already have a service record in this branch.');
      vehicles.push(vehicle);
    }
    const duplicateFleet = await c.env.DB.prepare('SELECT 1 AS found FROM fleet_accounts WHERE shop_id=? AND name=? COLLATE NOCASE')
      .bind(scope.shopId, input.name).first();
    if (duplicateFleet) return (await replay(c, key, route, hash)) ?? jsonError(c, 409, 'CONFLICT', 'A fleet with this name already exists at the branch.');
    const claimedVehicle = await c.env.DB.prepare(`SELECT v.registration_display AS registration FROM fleet_account_vehicles fv
      JOIN vehicles v ON v.id=fv.vehicle_id WHERE fv.shop_id=? AND fv.vehicle_id IN (${vehicles.map(() => '?').join(',') || "''"}) LIMIT 1`)
      .bind(scope.shopId, ...vehicles.map(vehicle => vehicle.id)).first<{registration:string}>();
    if (claimedVehicle) return (await replay(c, key, route, hash)) ?? jsonError(c, 409, 'CONFLICT', `${claimedVehicle.registration} is already linked to a fleet at this branch.`);

    const id = crypto.randomUUID(); const at = nowUtcIso();
    const statements = [c.env.DB.prepare(`INSERT INTO fleet_accounts
      (id,shop_id,name,contact_name,phone,created_by_user_id,created_at) VALUES (?,?,?,?,?,?,?)`)
      .bind(id, scope.shopId, input.name, input.contactName, input.phone || null, c.get('actor').id, at),
    c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,created_at)
      VALUES (?,?,?,?,?,'fleet_account',?,?)`).bind(crypto.randomUUID(), c.get('requestId'), scope.shopId, c.get('actor').id, 'CREATE', id, at)];
    for (const vehicle of vehicles) {
      const linkId = crypto.randomUUID();
      statements.push(c.env.DB.prepare(`INSERT INTO fleet_account_vehicles
        (id,fleet_account_id,vehicle_id,shop_id,linked_by_user_id,linked_at) VALUES (?,?,?,?,?,?)`)
        .bind(linkId, id, vehicle.id, scope.shopId, c.get('actor').id, at));
      statements.push(c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,created_at)
        VALUES (?,?,?,?,?,'fleet_vehicle',?,?)`).bind(crypto.randomUUID(), c.get('requestId'), scope.shopId, c.get('actor').id, 'LINK', linkId, at));
    }
    const receiptBody = JSON.stringify({ data: { fleet: { id, shopId: scope.shopId, name: input.name,
      contactName: input.contactName, phone: input.phone || null, createdAt: at,
      vehicles: vehicles.map(vehicle => ({ id: vehicle.id, registration: vehicle.registration })) } },
      meta: { requestId: c.get('requestId') } });
    statements.push(c.env.DB.prepare(`INSERT INTO idempotency_keys
      (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at) VALUES (?,?,?,?,?,201,?,?)`)
      .bind(crypto.randomUUID(), key, c.get('actor').id, route, hash, receiptBody, at));
    try { await c.env.DB.batch(statements); }
    catch (error) {
      const raced = await replay(c, key, route, hash); if (raced) return raced;
      const message = error instanceof Error ? error.message : '';
      if (message.includes('UNIQUE constraint failed: fleet_accounts.shop_id, fleet_accounts.name')) return jsonError(c, 409, 'CONFLICT', 'A fleet with this name already exists at the branch.');
      if (message.includes('UNIQUE constraint failed: fleet_account_vehicles.shop_id, fleet_account_vehicles.vehicle_id')) return jsonError(c, 409, 'CONFLICT', 'A selected vehicle was linked to another fleet. Refresh the fleet list.');
      throw error;
    }
    return (await replay(c, key, route, hash))!;
  });

  app.post('/api/v1/fleets/:id/vehicles', async c => {
    const key = c.req.header('idempotency-key')?.trim();
    if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    const raw = await c.req.text(); let body: unknown;
    try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a vehicle registration.'); }
    const parsed = linkSchema.safeParse(body);
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a valid vehicle registration.');
    const id = c.req.param('id');
    const route = c.req.method + ':' + c.req.path;
    const hash = await hashRequestBody(raw);
    const fleet = await c.env.DB.prepare('SELECT id, shop_id AS shopId FROM fleet_accounts WHERE id=?')
      .bind(id).first<{id:string;shopId:string}>();
    if (!fleet) return jsonError(c, 404, 'NOT_FOUND', 'Fleet account not found.');
    const scope = resolveWriteShopScope(c.get('actor'), fleet.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const existing = await replay(c, key, route, hash); if (existing) return existing;
    const normalized = normalizeRegistration(parsed.data.registration);
    if (normalized.length < 4) return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a valid vehicle registration.');
    const vehicle = await c.env.DB.prepare(`SELECT v.id, v.registration_display AS registration, v.make_model AS makeModel
      FROM vehicles v WHERE v.registration_normalized=? AND EXISTS
        (SELECT 1 FROM job_cards j WHERE j.vehicle_id=v.id AND j.shop_id=?)`)
      .bind(normalized, scope.shopId).first<{id:string;registration:string;makeModel:string}>();
    if (!vehicle) return jsonError(c, 404, 'NOT_FOUND', 'Vehicle not found in this branch service history.');
    const linked = await c.env.DB.prepare(`SELECT 1 AS found FROM fleet_account_vehicles
      WHERE shop_id=? AND vehicle_id=?`).bind(scope.shopId, vehicle.id).first();
    if (linked) return (await replay(c, key, route, hash)) ?? jsonError(c, 409, 'CONFLICT', 'This vehicle is already linked to a fleet at this branch.');

    const linkId = crypto.randomUUID(); const at = nowUtcIso();
    const responseBody = JSON.stringify({ data: { vehicle: { id: vehicle.id, registration: vehicle.registration,
      makeModel: vehicle.makeModel, fleetId: id, shopId: scope.shopId, linkedAt: at } }, meta: { requestId: c.get('requestId') } });
    try {
      await c.env.DB.batch([
        c.env.DB.prepare(`INSERT INTO fleet_account_vehicles
          (id,fleet_account_id,vehicle_id,shop_id,linked_by_user_id,linked_at) VALUES (?,?,?,?,?,?)`)
          .bind(linkId, id, vehicle.id, scope.shopId, c.get('actor').id, at),
        c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,created_at)
          VALUES (?,?,?,?,?,'fleet_vehicle',?,?)`).bind(crypto.randomUUID(), c.get('requestId'), scope.shopId,
          c.get('actor').id, 'LINK', linkId, at),
        c.env.DB.prepare(`INSERT INTO idempotency_keys
          (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
          VALUES (?,?,?,?,?,201,?,?)`).bind(crypto.randomUUID(), key, c.get('actor').id, route, hash, responseBody, at),
      ]);
    } catch (error) {
      const raced = await replay(c, key, route, hash); if (raced) return raced;
      const message = error instanceof Error ? error.message : '';
      if (message.includes('UNIQUE constraint failed: fleet_account_vehicles.shop_id, fleet_account_vehicles.vehicle_id')) {
        return jsonError(c, 409, 'CONFLICT', 'This vehicle was linked to a fleet at this branch. Refresh the fleet list.');
      }
      throw error;
    }
    return (await replay(c, key, route, hash))!;
  });

  app.get('/api/v1/fleets/:id/vehicle-history', async c => {
    const fleet = await c.env.DB.prepare('SELECT id,shop_id AS shopId FROM fleet_accounts WHERE id=?')
      .bind(c.req.param('id')).first<{id:string;shopId:string}>();
    if (!fleet) return jsonError(c, 404, 'NOT_FOUND', 'Fleet account not found.');
    const scope = resolveReadShopScope(c.get('actor'), fleet.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT e.id, e.link_id AS linkId,
      e.registration_snapshot AS registration, e.make_model_snapshot AS makeModel, e.linked_at AS linkedAt,
      linked.display_name AS linkedByName, e.reason, e.created_at AS unlinkedAt, actor.display_name AS unlinkedByName
      FROM fleet_vehicle_unlink_events e
      JOIN users_profiles linked ON linked.id=e.linked_by_user_id JOIN users_profiles actor ON actor.id=e.created_by
      WHERE e.fleet_account_id=? AND e.shop_id=? ORDER BY e.created_at DESC, e.id DESC LIMIT 100`)
      .bind(fleet.id, fleet.shopId).all();
    return jsonSuccess(c, { history: results });
  });

  app.post('/api/v1/fleets/:id/vehicles/:linkId/unlink', async c => {
    const key = c.req.header('idempotency-key')?.trim();
    if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    const raw = await c.req.text(); let body: unknown;
    try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a reason for removing the link.'); }
    const parsed = unlinkSchema.safeParse(body);
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a reason for removing the link.');
    const fleet = await c.env.DB.prepare('SELECT id,shop_id AS shopId FROM fleet_accounts WHERE id=?')
      .bind(c.req.param('id')).first<{id:string;shopId:string}>();
    if (!fleet) return jsonError(c, 404, 'NOT_FOUND', 'Fleet account not found.');
    const scope = resolveWriteShopScope(c.get('actor'), fleet.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const route = `${c.req.method}:${c.req.path}`, hash = await hashRequestBody(raw);
    const prior = await replay(c, key, route, hash); if (prior) return prior;
    const link = await c.env.DB.prepare(`SELECT l.id,l.vehicle_id AS vehicleId,l.linked_by_user_id AS linkedBy,l.linked_at AS linkedAt,
      v.registration_display AS registration,v.make_model AS makeModel
      FROM fleet_account_vehicles l JOIN vehicles v ON v.id=l.vehicle_id WHERE l.id=? AND l.fleet_account_id=? AND l.shop_id=?`)
      .bind(c.req.param('linkId'),fleet.id,fleet.shopId).first<{id:string;vehicleId:string;linkedBy:string;linkedAt:string;registration:string;makeModel:string}>();
    if (!link) return (await replay(c,key,route,hash)) ?? jsonError(c, 409, 'CONFLICT', 'This vehicle link has changed. Refresh the fleet.');
    const eventId = crypto.randomUUID(), at = nowUtcIso();
    const responseBody = JSON.stringify({ data: { eventId, linkId:link.id, fleetId:fleet.id }, meta: { requestId:c.get('requestId') } });
    try {
      await c.env.DB.batch([
        c.env.DB.prepare(`INSERT INTO fleet_vehicle_unlink_events
          (id,link_id,fleet_account_id,vehicle_id,registration_snapshot,make_model_snapshot,shop_id,linked_by_user_id,linked_at,reason,created_by,created_at)
          VALUES (?,?,?,?,?,?,?,?,?,?,?,?)`)
          .bind(eventId,link.id,fleet.id,link.vehicleId,link.registration,link.makeModel,fleet.shopId,link.linkedBy,link.linkedAt,parsed.data.reason,c.get('actor').id,at),
        c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,payload_json,created_at)
          VALUES (?,?,?,?,'UNLINK','fleet_vehicle',?,?,?)`)
          .bind(crypto.randomUUID(),c.get('requestId'),fleet.shopId,c.get('actor').id,link.id,JSON.stringify({fleetId:fleet.id,eventId}),at),
        c.env.DB.prepare(`INSERT INTO idempotency_keys (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
          VALUES (?,?,?,?,?,200,?,?)`).bind(crypto.randomUUID(),key,c.get('actor').id,route,hash,responseBody,at),
      ]);
    } catch (error) {
      const raced = await replay(c,key,route,hash); if (raced) return raced;
      if (error instanceof Error && (error.message.includes('FLEET_VEHICLE_UNLINK_STALE') || error.message.includes('UNIQUE constraint failed: fleet_vehicle_unlink_events.link_id')))
        return jsonError(c, 409, 'CONFLICT', 'This vehicle link has changed. Refresh the fleet.');
      throw error;
    }
    return (await replay(c,key,route,hash))!;
  });

  app.get('/api/v1/fleets/:id/contacts', async c => {
    const fleet = await c.env.DB.prepare('SELECT id, shop_id AS shopId FROM fleet_accounts WHERE id=?')
      .bind(c.req.param('id')).first<{ id: string; shopId: string }>();
    if (!fleet) return jsonError(c, 404, 'NOT_FOUND', 'Fleet account not found.');
    const scope = resolveReadShopScope(c.get('actor'), fleet.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT id, contact_name AS contactName, role_title AS roleTitle,
      phone, can_authorize_work AS canAuthorizeWork, authorization_note AS authorizationNote,
      active, revision, created_at AS createdAt FROM fleet_contacts WHERE fleet_account_id=? AND shop_id=?
      ORDER BY active DESC, can_authorize_work DESC, contact_name COLLATE NOCASE`)
      .bind(fleet.id, scope.shopId).all();
    return jsonSuccess(c, { contacts: results });
  });

  app.post('/api/v1/fleets/:id/contacts', async c => {
    const key = c.req.header('idempotency-key')?.trim();
    if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    const raw = await c.req.text(); let body: unknown;
    try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter valid fleet contact details.'); }
    const parsed = contactSchema.safeParse(body);
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', parsed.error.issues[0]?.message ?? 'Check the contact details.');
    const input = parsed.data;
    const id = c.req.param('id');
    const fleet = await c.env.DB.prepare('SELECT id, shop_id AS shopId FROM fleet_accounts WHERE id=?')
      .bind(id).first<{ id: string; shopId: string }>();
    if (!fleet) return jsonError(c, 404, 'NOT_FOUND', 'Fleet account not found.');
    const scope = resolveWriteShopScope(c.get('actor'), fleet.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const route = `${c.req.method}:${c.req.path}`;
    const hash = await hashRequestBody(raw);
    const existing = await replay(c, key, route, hash); if (existing) return existing;
    const contactId = crypto.randomUUID();
    const at = nowUtcIso();
    const phone = input.phone || '';
    const responseBody = JSON.stringify({ data: { contact: { id: contactId, fleetId: fleet.id, shopId: scope.shopId,
      contactName: input.contactName, roleTitle: input.roleTitle, phone, canAuthorizeWork: input.canAuthorizeWork ? 1 : 0,
      authorizationNote: input.authorizationNote, active: 1, revision: 0, createdAt: at } }, meta: { requestId: c.get('requestId') } });
    try {
      await c.env.DB.batch([
        c.env.DB.prepare(`INSERT INTO fleet_contacts (id,fleet_account_id,shop_id,contact_name,role_title,phone,
          can_authorize_work,authorization_note,created_at,created_by_user_id) VALUES (?,?,?,?,?,?,?,?,?,?)`)
          .bind(contactId, fleet.id, scope.shopId, input.contactName, input.roleTitle, phone,
            input.canAuthorizeWork ? 1 : 0, input.authorizationNote, at, c.get('actor').id),
        c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,payload_json,created_at)
          VALUES (?,?,?,?,?,'fleet_contact',?,?,?)`).bind(crypto.randomUUID(), c.get('requestId'), scope.shopId,
          c.get('actor').id, 'CREATE', contactId, JSON.stringify({ fleetId: fleet.id, canAuthorizeWork: input.canAuthorizeWork }), at),
        c.env.DB.prepare(`INSERT INTO fleet_contact_history (id,contact_id,fleet_account_id,shop_id,action,revision,snapshot_json,actor_user_id,created_at)
          VALUES (?,?,?,?,'CREATE',0,?,?,?)`).bind(crypto.randomUUID(), contactId, fleet.id, scope.shopId,
          JSON.stringify({ contactName: input.contactName, roleTitle: input.roleTitle, phone, canAuthorizeWork: input.canAuthorizeWork,
            authorizationNote: input.authorizationNote, active: true }), c.get('actor').id, at),
        c.env.DB.prepare(`INSERT INTO idempotency_keys (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
          VALUES (?,?,?,?,?,201,?,?)`).bind(crypto.randomUUID(), key, c.get('actor').id, route, hash, responseBody, at),
      ]);
    } catch (error) {
      const raced = await replay(c, key, route, hash); if (raced) return raced;
      const message = error instanceof Error ? error.message : '';
      if (message.includes('FLEET_CONTACT_SCOPE')) return jsonError(c, 409, 'CONFLICT', 'The fleet branch changed. Refresh and retry.');
      throw error;
    }
    return (await replay(c, key, route, hash))!;
  });

  app.get('/api/v1/fleets/:id/contacts/:contactId/history', async c => {
    const fleetId = c.req.param('id');
    const fleet = await c.env.DB.prepare('SELECT id, shop_id AS shopId FROM fleet_accounts WHERE id=?')
      .bind(fleetId).first<{ id: string; shopId: string }>();
    if (!fleet) return jsonError(c, 404, 'NOT_FOUND', 'Fleet account not found.');
    const scope = resolveReadShopScope(c.get('actor'), fleet.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT h.id, h.action, h.revision, h.snapshot_json AS snapshotJson,
      h.created_at AS createdAt, u.display_name AS actorName FROM fleet_contact_history h
      JOIN users_profiles u ON u.id=h.actor_user_id WHERE h.contact_id=? AND h.fleet_account_id=? AND h.shop_id=?
      ORDER BY h.revision DESC LIMIT 100`).bind(c.req.param('contactId'), fleetId, scope.shopId).all();
    return jsonSuccess(c, { history: results });
  });

  app.post('/api/v1/fleets/:id/contacts/:contactId/update', async c => {
    const key = c.req.header('idempotency-key')?.trim();
    if (!key || key.length > 128) return jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.');
    const raw = await c.req.text(); let body: unknown;
    try { body = JSON.parse(raw); } catch { return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter valid contact details.'); }
    const parsed = updateContactSchema.safeParse(body);
    if (!parsed.success) return jsonError(c, 400, 'VALIDATION_ERROR', parsed.error.issues[0]?.message ?? 'Check the contact details.');
    const input = parsed.data;
    const fleetId = c.req.param('id'); const contactId = c.req.param('contactId');
    const fleet = await c.env.DB.prepare('SELECT id, shop_id AS shopId FROM fleet_accounts WHERE id=?')
      .bind(fleetId).first<{ id: string; shopId: string }>();
    if (!fleet) return jsonError(c, 404, 'NOT_FOUND', 'Fleet account not found.');
    const scope = resolveWriteShopScope(c.get('actor'), fleet.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const route = `${c.req.method}:${c.req.path}`; const hash = await hashRequestBody(raw);
    const existing = await replay(c, key, route, hash); if (existing) return existing;
    const current = await c.env.DB.prepare(`SELECT id, revision, active, can_authorize_work AS canAuthorizeWork
      FROM fleet_contacts WHERE id=? AND fleet_account_id=? AND shop_id=?`).bind(contactId, fleetId, scope.shopId)
      .first<{ id: string; revision: number; active: number; canAuthorizeWork: number }>();
    if (!current) return jsonError(c, 404, 'NOT_FOUND', 'Fleet contact not found.');
    if (!current.active) return jsonError(c, 409, 'CONFLICT', 'This contact is deactivated and cannot be changed.');
    if (!input.active && input.canAuthorizeWork) return jsonError(c, 400, 'VALIDATION_ERROR', 'Remove work authorization before deactivating this contact.');
    const action = !input.active ? 'DEACTIVATE' : current.canAuthorizeWork === 1 && !input.canAuthorizeWork
      ? 'REVOKE_AUTHORIZATION' : 'UPDATE';
    const revision = input.expectedRevision + 1; const at = nowUtcIso(); const token = crypto.randomUUID();
    const snapshot = { contactName: input.contactName, roleTitle: input.roleTitle, phone: input.phone,
      canAuthorizeWork: input.canAuthorizeWork, authorizationNote: input.canAuthorizeWork ? input.authorizationNote : '', active: input.active };
    const responseBody = JSON.stringify({ data: { contact: { id: contactId, fleetId, shopId: scope.shopId,
      ...snapshot, revision, createdAt: at } }, meta: { requestId: c.get('requestId') } });
    try {
      const batch = await c.env.DB.batch([
        c.env.DB.prepare(`UPDATE fleet_contacts SET contact_name=?, role_title=?, phone=?, can_authorize_work=?, authorization_note=?,
          active=?, revision=revision+1, write_token=? WHERE id=? AND fleet_account_id=? AND shop_id=? AND revision=? AND active=1`)
          .bind(input.contactName, input.roleTitle, input.phone, input.canAuthorizeWork ? 1 : 0,
            snapshot.authorizationNote, input.active ? 1 : 0, token, contactId, fleetId, scope.shopId, input.expectedRevision),
        c.env.DB.prepare(`INSERT INTO fleet_contact_history (id,contact_id,fleet_account_id,shop_id,action,revision,snapshot_json,actor_user_id,created_at)
          SELECT ?,?,?,?, ?,?,?,?,? FROM fleet_contacts WHERE id=? AND write_token=?`)
          .bind(crypto.randomUUID(), contactId, fleetId, scope.shopId, action, revision, JSON.stringify(snapshot), c.get('actor').id, at, contactId, token),
        c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,payload_json,created_at)
          SELECT ?,?,?,?,?, 'fleet_contact',?,?,? FROM fleet_contacts WHERE id=? AND write_token=?`)
          .bind(crypto.randomUUID(), c.get('requestId'), scope.shopId, c.get('actor').id, action, contactId,
            JSON.stringify({ fleetId, revision, canAuthorizeWork: input.canAuthorizeWork, active: input.active }), at, contactId, token),
        c.env.DB.prepare(`INSERT INTO idempotency_keys (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
          SELECT ?,?,?,?,?,200,?,? FROM fleet_contacts WHERE id=? AND write_token=?`)
          .bind(crypto.randomUUID(), key, c.get('actor').id, route, hash, responseBody, at, contactId, token),
      ]);
      if (batch[0]?.meta.changes !== 1) {
        const raced = await replay(c, key, route, hash); if (raced) return raced;
        return jsonError(c, 409, 'CONFLICT', 'This fleet contact changed. Refresh it before saving.');
      }
      return (await replay(c, key, route, hash))!;
    } catch (error) {
      const raced = await replay(c, key, route, hash); if (raced) return raced;
      throw error;
    }
  });
}
