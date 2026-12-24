import type { Context, Hono } from 'hono';
import { z } from 'zod';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { nowUtcIso } from './lib/date.js';
import { findIdempotencyRecord, hashRequestBody } from './lib/idempotency.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
type CatalogContext = Context<Bindings>;
const segments = ['TWO_WHEELER', 'HATCHBACK', 'SEDAN', 'COMPACT_SUV', 'SUV_7', 'LUXURY'] as const;
const createSchema = z.object({
  shopId: z.string().trim().min(1), packageName: z.string().trim().min(1).max(80),
  segment: z.enum(segments), amountPaise: z.number().int().min(1).max(100_000_000),
  itemType: z.enum(['SERVICE', 'ADD_ON']).default('SERVICE'),
});
const updateSchema = z.object({
  expectedVersion: z.number().int().nonnegative(), packageName: z.string().trim().min(1).max(80),
  segment: z.enum(segments), amountPaise: z.number().int().min(1).max(100_000_000), isActive: z.boolean(),
  itemType: z.enum(['SERVICE', 'ADD_ON']).default('SERVICE'),
});
const selectCatalog = `SELECT id, shop_id AS shopId, package_name AS packageName, segment,
  amount_paise AS amountPaise, item_type AS itemType, is_active AS isActive, version, created_at AS createdAt, updated_at AS updatedAt
  FROM wash_pricing_catalog`;

async function replay(c: CatalogContext, key: string, route: string, hash: string) {
  const prior = await findIdempotencyRecord(c.env.DB, key, c.get('actor').id, route);
  if (!prior) return null;
  if (prior.request_hash !== hash) return jsonError(c, 409, 'IDEMPOTENCY_CONFLICT', 'This request key was already used with different details.');
  return new Response(prior.response_body, { status: prior.response_status,
    headers: { 'content-type': 'application/json; charset=UTF-8', 'x-idempotent-replay': 'true' } });
}

async function parseCommand<T extends z.ZodType>(c: CatalogContext, schema: T) {
  const key = c.req.header('idempotency-key')?.trim();
  if (!key || key.length > 128) return { response: jsonError(c, 400, 'MISSING_IDEMPOTENCY_KEY', 'A request key is required.') };
  const raw = await c.req.text(); let body: unknown;
  try { body = JSON.parse(raw); } catch { return { response: jsonError(c, 400, 'VALIDATION_ERROR', 'Enter valid catalog details.') }; }
  const parsed = schema.safeParse(body);
  if (!parsed.success) return { response: jsonError(c, 400, 'VALIDATION_ERROR', 'Check the package name, vehicle segment, and price.') };
  const route = c.req.method + ':' + c.req.path;
  const hash = await hashRequestBody(raw);
  return { key, route, hash, input: parsed.data };
}

function accessWrite(c: CatalogContext, shopId: string) {
  if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only an owner can manage wash prices.');
  const scope = resolveWriteShopScope(c.get('actor'), shopId);
  if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
  return scope.shopId;
}

function audit(c: CatalogContext, shopId: string, itemId: string, action: string, token: string, at: string) {
  return c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,created_at)
    SELECT ?,?,?,?,?, 'wash_pricing_catalog', ?, ? FROM wash_pricing_catalog WHERE id=? AND write_token=?`)
    .bind(crypto.randomUUID(), c.get('requestId'), shopId, c.get('actor').id, action, itemId, at, itemId, token);
}

function receipt(c: CatalogContext, key: string, route: string, hash: string, itemId: string, token: string, at: string) {
  return c.env.DB.prepare(`INSERT INTO idempotency_keys
    (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
    SELECT ?,?,?,?,?,201,json_object('data',json_object('item',json_object(
      'id',id,'shopId',shop_id,'packageName',package_name,'segment',segment,'amountPaise',amount_paise,'itemType',item_type,
      'isActive',json(CASE is_active WHEN 1 THEN 'true' ELSE 'false' END),'version',version,
      'createdAt',created_at,'updatedAt',updated_at)),'meta',json_object('requestId',?)),?
      FROM wash_pricing_catalog WHERE id=? AND write_token=?`)
    .bind(crypto.randomUUID(), key, c.get('actor').id, route, hash, c.get('requestId'), at, itemId, token);
}

export function registerWashCatalogRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/wash-catalog', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const segment = c.req.query('segment');
    if (segment && !segments.includes(segment as typeof segments[number])) return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose a valid vehicle segment.');
    const active = c.req.query('active');
    const activeSql = active === 'true' ? 'AND is_active=1' : active === 'false' ? 'AND is_active=0' : '';
    const segmentSql = segment ? 'AND segment=?' : '';
    const params: (string | null)[] = [scope.shopId, scope.shopId];
    if (segment) params.push(segment);
    const { results } = await c.env.DB.prepare(`${selectCatalog} WHERE (? IS NULL OR shop_id=?) ${activeSql} ${segmentSql} ORDER BY shop_id, segment, package_name COLLATE NOCASE`)
      .bind(...params).all<Record<string, unknown>>();
    return jsonSuccess(c, { items: results.map(item => ({ ...item, isActive: item.isActive === 1 })) });
  });

  app.post('/api/v1/wash-catalog', async c => {
    const parsed = await parseCommand(c, createSchema);
    if ('response' in parsed) return parsed.response;
    const { key, route, hash, input } = parsed;
    const shopId = accessWrite(c, input.shopId);
    if (typeof shopId !== 'string') return shopId;
    const previous = await replay(c, key, route, hash); if (previous) return previous;
    const shop = await c.env.DB.prepare('SELECT id FROM shops WHERE id=? AND is_active=1').bind(shopId).first();
    if (!shop) return jsonError(c, 404, 'NOT_FOUND', 'Branch not found.');
    const duplicate = await c.env.DB.prepare(`SELECT 1 AS found FROM wash_pricing_catalog WHERE shop_id=? AND segment=? AND package_name=? COLLATE NOCASE`)
      .bind(shopId, input.segment, input.packageName).first();
    if (duplicate) return (await replay(c, key, route, hash)) ?? jsonError(c, 409, 'CONFLICT', 'This package already exists for the selected segment at this branch.');
    const id = crypto.randomUUID(), token = crypto.randomUUID(), at = nowUtcIso();
    const response = JSON.stringify({ data: { item: { id, shopId, packageName: input.packageName, segment: input.segment, itemType: input.itemType,
      amountPaise: input.amountPaise, isActive: true, version: 0, createdAt: at, updatedAt: at } }, meta: { requestId: c.get('requestId') } });
    try {
      await c.env.DB.batch([
        c.env.DB.prepare(`INSERT INTO wash_pricing_catalog
          (id,shop_id,package_name,segment,amount_paise,item_type,is_active,version,write_token,created_by_user_id,updated_by_user_id,created_at,updated_at)
          VALUES (?,?,?,?,?,?,1,0,?,?,?, ?,?)`).bind(id, shopId, input.packageName, input.segment, input.amountPaise, input.itemType, token, c.get('actor').id, c.get('actor').id, at, at),
        c.env.DB.prepare(`INSERT INTO audit_logs (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,created_at)
          VALUES (?,?,?,?,?,'wash_pricing_catalog',?,?)`).bind(crypto.randomUUID(), c.get('requestId'), shopId, c.get('actor').id, 'CREATE', id, at),
        c.env.DB.prepare(`INSERT INTO idempotency_keys (id,idempotency_key,actor_user_id,route_key,request_hash,response_status,response_body,created_at)
          VALUES (?,?,?,?,?,201,?,?)`).bind(crypto.randomUUID(), key, c.get('actor').id, route, hash, response, at),
      ]);
    } catch (error) {
      const raced = await replay(c, key, route, hash); if (raced) return raced;
      const message = error instanceof Error ? error.message : '';
      if (message.includes('UNIQUE constraint failed: wash_pricing_catalog.shop_id, wash_pricing_catalog.segment, wash_pricing_catalog.package_name')) {
        return jsonError(c, 409, 'CONFLICT', 'This package already exists for the selected segment at this branch.');
      }
      throw error;
    }
    return (await replay(c, key, route, hash))!;
  });

  app.post('/api/v1/wash-catalog/:id/update', async c => {
    const parsed = await parseCommand(c, updateSchema);
    if ('response' in parsed) return parsed.response;
    const { key, route, hash, input } = parsed;
    const id = c.req.param('id');
    const current = await c.env.DB.prepare('SELECT shop_id AS shopId FROM wash_pricing_catalog WHERE id=?').bind(id).first<{shopId:string}>();
    if (!current) return jsonError(c, 404, 'NOT_FOUND', 'Wash package not found.');
    const shopId = accessWrite(c, current.shopId);
    if (typeof shopId !== 'string') return shopId;
    const previous = await replay(c, key, route, hash); if (previous) return previous;
    const duplicate = await c.env.DB.prepare(`SELECT 1 AS found FROM wash_pricing_catalog WHERE shop_id=? AND segment=?
      AND package_name=? COLLATE NOCASE AND id!=?`).bind(shopId, input.segment, input.packageName, id).first();
    if (duplicate) return (await replay(c, key, route, hash)) ?? jsonError(c, 409, 'CONFLICT', 'Another package already uses this name and segment at this branch.');
    const token = crypto.randomUUID(), at = nowUtcIso();
    try {
      await c.env.DB.batch([
        c.env.DB.prepare(`UPDATE wash_pricing_catalog SET package_name=?,segment=?,amount_paise=?,is_active=?,item_type=?,
          version=version+1,write_token=?,updated_by_user_id=?,updated_at=? WHERE id=? AND shop_id=? AND version=?`)
          .bind(input.packageName, input.segment, input.amountPaise, input.isActive ? 1 : 0, input.itemType, token,
            c.get('actor').id, at, id, shopId, input.expectedVersion),
        audit(c, shopId, id, 'UPDATE', token, at),
        receipt(c, key, route, hash, id, token, at),
      ]);
    } catch (error) {
      const raced = await replay(c, key, route, hash); if (raced) return raced;
      const message = error instanceof Error ? error.message : '';
      if (message.includes('UNIQUE constraint failed: wash_pricing_catalog.shop_id, wash_pricing_catalog.segment, wash_pricing_catalog.package_name')) {
        return jsonError(c, 409, 'CONFLICT', 'Another package already uses this name and segment at this branch.');
      }
      throw error;
    }
    return (await replay(c, key, route, hash)) ?? jsonError(c, 409, 'CONFLICT', 'The package changed. Refresh the catalog and try again.');
  });
}
