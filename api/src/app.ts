import { Hono } from 'hono';
import { cors } from 'hono/cors';
import { z } from 'zod';
import { readCashSummary, readJobBilling, readWorkshopRecords, registerBillingRoutes } from './billing.js';
import { registerWashRoutes } from './wash.js';
import { registerCounterSaleRoutes } from './counter_sales.js';
import { registerStaffRoutes } from './staff.js';
import { registerInventoryRoutes } from './inventory.js';
import { registerDirectoryRoutes } from './directory.js';
import { registerJobPartRoutes } from './job_parts.js';
import { registerFollowupRoutes } from './followups.js';
import { registerAppointmentsRoutes } from './appointments.js';
import { registerAppointmentJobLinkRoutes } from './appointment_job_links.js';
import { registerWarrantyRoutes } from './warranty.js';
import { registerStockCountRoutes } from './stock_counts.js';
import { registerToolsRegisterRoutes } from './tools_register.js';
import { registerReportRoutes } from './reports.js';
import { registerFleetRoutes } from './fleets.js';
import { registerVehicleReminderRoutes } from './vehicle_reminders.js';
import { registerVehicleOdometerRoutes } from './vehicle_odometer.js';
import { registerStockTransferRoutes } from './stock_transfers.js';
import { registerStaffLeaveRoutes } from './staff_leave.js';
import { registerWashCatalogRoutes } from './wash_catalog.js';
import { registerCustomerContactRoutes } from './customer_contacts.js';
import { registerProfileEditRoutes } from './profile_edits.js';
import { registerVehicleOwnershipRoutes } from './vehicle_ownership.js';
import { registerDeferredWorkRoutes } from './deferred_work.js';
import { registerToolMaintenanceRoutes } from './tool_maintenance.js';
import { registerCustomerDuplicateRoutes } from './customer_duplicates.js';
import { registerSupplierRoutes } from './suppliers.js';
import {
  createAuthMiddleware,
  resolveReadShopScope,
  resolveWriteShopScope,
  type TokenVerifier,
} from './lib/auth.js';
import { getBusinessDate, normalizeRegistration, nowUtcIso } from './lib/date.js';
import { findIdempotencyRecord, hashRequestBody } from './lib/idempotency.js';
import { logStructured } from './lib/logger.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

export interface AppOptions {
  tokenVerifier?: TokenVerifier;
}

const JOB_STAGES = [
  'CHECKED_IN',
  'INSPECTION_AND_ESTIMATE',
  'WAITING_APPROVAL',
  'WORK_IN_PROGRESS',
  'WAITING_FOR_PARTS',
  'QUALITY_CHECK_AND_WASH',
  'READY_FOR_DELIVERY',
  'DELIVERED_AND_CLOSED',
] as const;

// Older jobs contain free-form promises. Keep their recorded flag until a
// structured deadline is available, and calculate new deadlines at read time.
const overdueSql = `CASE WHEN j.stage IN ('READY_FOR_DELIVERY', 'DELIVERED_AND_CLOSED') THEN 0
  WHEN julianday(j.promised_at) IS NOT NULL THEN julianday(j.promised_at) < julianday('now')
  ELSE j.is_overdue END`;

const createJobSchema = z.object({
  shopId: z.string().trim().min(1),
  registration: z
    .string()
    .trim()
    .min(4)
    .max(18)
    .regex(/^[A-Za-z0-9 ]+$/, 'Registration must contain letters, numbers, and spaces only.'),
  makeModel: z.string().trim().min(2).max(60),
  segment: z
    .enum(['TWO_WHEELER', 'HATCHBACK', 'SEDAN', 'COMPACT_SUV', 'SUV_7', 'LUXURY'])
    .default('HATCHBACK'),
  customerName: z.string().trim().max(60).optional().default('Walk-in customer'),
  complaintSummary: z.string().trim().min(1).max(200),
  estimatedTotalPaise: z.number().int().min(0).max(100_000_000).optional().default(0),
  promisedAt: z.string().trim().max(32).optional().default('To be confirmed'),
  odometerKm: z.number().int().min(0).max(2_000_000).optional(),
  assignedStaffName: z.string().trim().max(60).optional(),
  fuelLevel: z.enum(['Empty', '1/4', '1/2', '3/4', 'Full']).optional(),
  belongings: z.array(z.string().trim().min(1).max(60)).max(30).optional(),
  appointmentId: z.string().trim().min(1).max(100).optional(),
  confirmedDifferentCustomerOwnerId: z.string().trim().min(1).max(100).optional(),
});

const updateStageSchema = z.object({
  stage: z.enum(JOB_STAGES),
  note: z.string().trim().max(200).optional(),
  expectedRevision: z.number().int().nonnegative().optional(),
});

function parseFeatureFlags(raw?: string): Record<string, boolean> {
  if (!raw) return {};
  try {
    const parsed = JSON.parse(raw) as unknown;
    if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
      const result: Record<string, boolean> = {};
      for (const [key, val] of Object.entries(parsed)) {
        if (typeof val === 'boolean') result[key] = val;
      }
      return result;
    }
  } catch {
    // Ignore malformed flags; return empty defaults.
  }
  return {};
}

function sanitizeRequestId(raw?: string): string {
  if (raw && /^[A-Za-z0-9_-]{8,64}$/.test(raw)) {
    return raw;
  }
  return `req_${crypto.randomUUID()}`;
}

interface JobRow {
  id: string;
  jobNumber: number;
  shopId: string;
  stage: string;
  complaintSummary: string;
  assignedStaffName: string | null;
  promisedAt: string | null;
  isOverdue: number;
  estimatedTotalPaise: number;
  businessDate: string;
  registrationDisplay: string;
  registrationNormalized: string;
  makeModel: string;
  customerName: string;
}

export function createApp(options: AppOptions = {}) {
  const app = new Hono<{ Bindings: Env; Variables: AppVariables }>();

  app.use(
    '*',
    cors({
      origin: '*',
      allowMethods: ['GET', 'POST', 'PUT', 'PATCH', 'OPTIONS'],
      allowHeaders: [
        'Authorization',
        'Content-Type',
        'Idempotency-Key',
        'x-dev-user-id',
        'x-request-id',
      ],
      exposeHeaders: ['x-request-id', 'x-idempotent-replay'],
    }),
  );

  app.use('*', async (c, next) => {
    const startedAt = Date.now();
    const requestId = sanitizeRequestId(c.req.header('x-request-id'));
    c.set('requestId', requestId);
    c.header('x-request-id', requestId);
    await next();
    const actor = c.get('actor');
    logStructured('info', {
      requestId,
      method: c.req.method,
      path: c.req.path,
      status: c.res.status,
      actorUserId: actor?.id ?? null,
      role: actor?.role ?? null,
      durationMs: Date.now() - startedAt,
    });
  });

  app.onError((err, c) => {
    const requestId = c.get('requestId') || `req_${crypto.randomUUID()}`;
    logStructured('error', {
      requestId,
      method: c.req.method,
      path: c.req.path,
      errorName: err instanceof Error ? err.name : 'UnknownError',
      errorMessage: err instanceof Error ? err.message : 'Unexpected failure',
    });
    return jsonError(c, 500, 'INTERNAL_ERROR', 'An unexpected server error occurred.');
  });

  app.notFound((c) => {
    return jsonError(c, 404, 'NOT_FOUND', 'The requested endpoint does not exist.');
  });

  app.get('/health', async (c) => {
    const row = await c.env.DB.prepare('SELECT 1 AS ok').first<{ ok: number }>();
    return jsonSuccess(c, {
      status: row?.ok === 1 ? 'ok' : 'degraded',
      database: row?.ok === 1 ? 'connected' : 'unreachable',
      environment: c.env.ENVIRONMENT || 'local',
      timezone: c.env.TIMEZONE || 'Asia/Kolkata',
      timestampUtc: nowUtcIso(),
    });
  });

  app.use('/api/v1/*', createAuthMiddleware(options.tokenVerifier));
  registerBillingRoutes(app);
  registerWashRoutes(app);
  registerCounterSaleRoutes(app);
  registerStaffRoutes(app);
  registerInventoryRoutes(app);
  registerJobPartRoutes(app);
  registerFollowupRoutes(app);
  registerAppointmentsRoutes(app);
  registerAppointmentJobLinkRoutes(app);
  registerWarrantyRoutes(app);
  registerStockCountRoutes(app);
  registerToolsRegisterRoutes(app);
  registerReportRoutes(app);
  registerFleetRoutes(app);
  registerVehicleReminderRoutes(app);
  registerVehicleOdometerRoutes(app);
  registerStockTransferRoutes(app);
  registerStaffLeaveRoutes(app);
  registerWashCatalogRoutes(app);
  registerCustomerContactRoutes(app);
  registerProfileEditRoutes(app);
  registerVehicleOwnershipRoutes(app);
  registerDeferredWorkRoutes(app);
  registerToolMaintenanceRoutes(app);
  registerCustomerDuplicateRoutes(app);
  registerSupplierRoutes(app);

  app.get('/api/v1/bootstrap', async (c) => {
    const actor = c.get('actor');
    const timeZone = c.env.TIMEZONE || 'Asia/Kolkata';
    const businessDate = getBusinessDate(new Date(), timeZone);

    const shopsQuery =
      actor.role === 'OWNER_ADMIN'
        ? c.env.DB.prepare(
            'SELECT id, code, name, city, timezone FROM shops WHERE is_active = 1 ORDER BY code ASC',
          )
        : c.env.DB.prepare(
            'SELECT id, code, name, city, timezone FROM shops WHERE is_active = 1 AND id = ? ORDER BY code ASC',
          ).bind(actor.assigned_shop_id);

    const { results: branches } = await shopsQuery.all<{
      id: string;
      code: string;
      name: string;
      city: string;
      timezone: string;
    }>();

    return jsonSuccess(c, {
      actor: {
        id: actor.id,
        displayName: actor.display_name,
        role: actor.role,
        assignedShopId: actor.assigned_shop_id,
      },
      canSelectAllBranches: actor.role === 'OWNER_ADMIN',
      branches,
      featureFlags: parseFeatureFlags(c.env.FEATURE_FLAGS),
      businessDate,
    });
  });

  app.get('/api/v1/overview', async (c) => {
    const actor = c.get('actor');
    const scope = resolveReadShopScope(actor, c.req.query('shop_id'));
    if (!scope.ok) {
      return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    }

    const timeZone = c.env.TIMEZONE || 'Asia/Kolkata';
    const businessDate = c.req.query('business_date')?.trim() || getBusinessDate(new Date(), timeZone);

    const jobFilter =
      scope.mode === 'all'
        ? "j.stage != 'DELIVERED_AND_CLOSED'"
        : "j.stage != 'DELIVERED_AND_CLOSED' AND j.shop_id = ?";

    const jobsStmt = c.env.DB.prepare(
      `SELECT
        j.id,
        j.job_number AS jobNumber,
        j.shop_id AS shopId,
        j.stage,
        j.complaint_summary AS complaintSummary,
        j.assigned_staff_name AS assignedStaffName,
        j.promised_at AS promisedAt,
        ${overdueSql} AS isOverdue,
        j.estimated_total_paise AS estimatedTotalPaise,
        j.business_date AS businessDate,
        COALESCE(j.registration_display_snapshot, v.registration_display) AS registrationDisplay,
        v.registration_normalized AS registrationNormalized,
        COALESCE(j.make_model_snapshot, v.make_model) AS makeModel,
        COALESCE(j.customer_name_snapshot, cu.name) AS customerName
      FROM job_cards j
      JOIN vehicles v ON v.id = j.vehicle_id
      JOIN customers cu ON cu.id = j.customer_id
      WHERE ${jobFilter}
      ORDER BY isOverdue DESC, j.created_at DESC
      LIMIT 50`,
    );

    const jobsResult =
      scope.mode === 'all'
        ? await jobsStmt.all<JobRow>()
        : await jobsStmt.bind(scope.shopId).all<JobRow>();

    const jobs = jobsResult.results.map((row) => ({
      ...row,
      isOverdue: row.isOverdue === 1,
    }));

    const cash = await readCashSummary(c.env.DB, scope.shopId, businessDate);
    const countsStatement = c.env.DB.prepare(
      `SELECT COUNT(*) AS openJobsCount,
        COUNT(CASE WHEN j.stage = 'READY_FOR_DELIVERY' THEN 1 END) AS readyForDeliveryCount,
        COUNT(CASE WHEN (${overdueSql}) = 1 THEN 1 END) AS overdueCount
        FROM job_cards j WHERE ${jobFilter}`,
    );
    const counts = await (scope.mode === 'single' ? countsStatement.bind(scope.shopId) : countsStatement)
      .first<{ openJobsCount: number; readyForDeliveryCount: number; overdueCount: number }>();

    const { results: washes } = await c.env.DB.prepare(
      `SELECT id, wash_number AS washNumber, shop_id AS shopId,
        registration_display AS registrationDisplay, package_name AS packageName,
        amount_paise AS amountPaise, stage, business_date AS businessDate
       FROM wash_orders WHERE stage != 'DELIVERED' AND (? IS NULL OR shop_id = ?)
       ORDER BY created_at DESC`,
    ).bind(scope.shopId, scope.shopId).all<Record<string, unknown>>();

    return jsonSuccess(c, {
      scope: { mode: scope.mode, shopId: scope.shopId },
      businessDate,
      kpis: {
        ...counts,
        washQueueCount: washes.length,
        openingPaise: cash.openingPaise,
        cashCollectedPaise: cash.cashCollectedPaise,
        upiCollectedPaise: cash.upiCollectedPaise,
        bankCollectedPaise: cash.bankCollectedPaise,
        cashExpensesPaise: cash.cashExpensesPaise,
        pendingDuesPaise: cash.pendingDuesPaise,
        expectedDrawerPaise: cash.expectedDrawerPaise,
      },
      jobs,
      washes,
    });
  });

  app.get('/api/v1/jobs', async (c) => {
    const actor = c.get('actor');
    const scope = resolveReadShopScope(actor, c.req.query('shop_id'));
    if (!scope.ok) {
      return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    }

    const rawQuery = (c.req.query('q') || '').trim();
    const offsetText = c.req.query('offset') ?? '0';
    if (!/^\d+$/.test(offsetText) || !Number.isSafeInteger(Number(offsetText))) {
      return jsonError(c, 400, 'VALIDATION_ERROR', 'Invalid jobs offset.');
    }
    const offset = Number(offsetText);
    const normQuery = normalizeRegistration(rawQuery);
    const whereClauses: string[] = [];
    const bindings: unknown[] = [];

    if (scope.mode === 'single') {
      whereClauses.push('j.shop_id = ?');
      bindings.push(scope.shopId);
    }
    if (rawQuery.length > 0) {
      whereClauses.push(
        '(v.registration_normalized LIKE ? OR UPPER(v.make_model) LIKE ? OR CAST(j.job_number AS TEXT) = ?)',
      );
      bindings.push(`%${normQuery}%`, `%${rawQuery.toUpperCase()}%`, rawQuery);
    }

    const whereSql = whereClauses.length ? `WHERE ${whereClauses.join(' AND ')}` : '';
    const sql = `SELECT
        j.id,
        j.job_number AS jobNumber,
        j.shop_id AS shopId,
        j.stage,
        j.complaint_summary AS complaintSummary,
        j.assigned_staff_name AS assignedStaffName,
        j.promised_at AS promisedAt,
        ${overdueSql} AS isOverdue,
        j.estimated_total_paise AS estimatedTotalPaise,
        j.business_date AS businessDate,
        COALESCE(j.registration_display_snapshot, v.registration_display) AS registrationDisplay,
        v.registration_normalized AS registrationNormalized,
        COALESCE(j.make_model_snapshot, v.make_model) AS makeModel,
        COALESCE(j.customer_name_snapshot, cu.name) AS customerName
      FROM job_cards j
      JOIN vehicles v ON v.id = j.vehicle_id
      JOIN customers cu ON cu.id = j.customer_id
      ${whereSql}
      ORDER BY j.created_at DESC, j.id DESC
      LIMIT 100 OFFSET ?`;

    const { results } = await c.env.DB.prepare(sql)
      .bind(...bindings, offset)
      .all<Record<string, unknown>>();

    return jsonSuccess(c, {
      jobs: results.map((row) => ({ ...row, isOverdue: row.isOverdue === 1 })),
    });
  });

  app.post('/api/v1/jobs', async (c) => {
    const actor = c.get('actor');
    const idempotencyKey = c.req.header('idempotency-key')?.trim();
    if (!idempotencyKey) {
      return jsonError(
        c,
        400,
        'MISSING_IDEMPOTENCY_KEY',
        'Idempotency-Key header is required for write operations.',
      );
    }

    const rawBody = await c.req.text();
    let parsedJson: unknown;
    try {
      parsedJson = JSON.parse(rawBody);
    } catch {
      return jsonError(c, 400, 'VALIDATION_ERROR', 'Request body must be valid JSON.');
    }

    const parsed = createJobSchema.safeParse(parsedJson);
    if (!parsed.success) {
      return jsonError(c, 400, 'VALIDATION_ERROR', 'Invalid job intake payload.', {
        issues: parsed.error.issues.map((i) => ({ path: i.path.join('.'), message: i.message })),
      });
    }

    const input = parsed.data;
    const regNorm = normalizeRegistration(input.registration);
    const regDisplay = input.registration.trim().toUpperCase();
    const writeScope = resolveWriteShopScope(actor, input.shopId);
    if (!writeScope.ok) {
      return jsonError(c, 403, 'BRANCH_FORBIDDEN', writeScope.message);
    }

    const routeKey = 'POST:/api/v1/jobs';
    const requestHash = await hashRequestBody(rawBody);
    const existing = await findIdempotencyRecord(c.env.DB, idempotencyKey, actor.id, routeKey);
    if (existing) {
      if (existing.request_hash !== requestHash) {
        return jsonError(
          c,
          409,
          'IDEMPOTENCY_CONFLICT',
          'Idempotency-Key was reused with a different request payload.',
        );
      }
      c.header('x-idempotent-replay', 'true');
      return new Response(existing.response_body, {
        status: existing.response_status,
        headers: {
          'content-type': 'application/json; charset=UTF-8',
          'x-request-id': c.get('requestId'),
          'x-idempotent-replay': 'true',
        },
      });
    }

    // Appointment intake is part of this same write batch as job creation and
    // link creation below. The database link trigger rechecks scope, status,
    // and registration at commit time, so a race cannot leave an unlinked job.
    if (input.appointmentId) {
      const appointment = await c.env.DB.prepare(
        'SELECT shop_id AS shopId, status, registration_display AS registration FROM appointments WHERE id=?',
      ).bind(input.appointmentId).first<{ shopId: string; status: string; registration: string }>();
      if (!appointment) return jsonError(c, 404, 'NOT_FOUND', 'Appointment not found.');
      const appointmentScope = resolveWriteShopScope(actor, appointment.shopId);
      if (!appointmentScope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', appointmentScope.message);
      if (appointment.shopId !== writeScope.shopId || appointment.status === 'CANCELLED' ||
          normalizeRegistration(appointment.registration) !== regNorm) {
        return jsonError(c, 409, 'CONFLICT', 'This appointment cannot be linked to the intake. Refresh the appointment and review its branch and registration.');
      }
      const linked = await c.env.DB.prepare('SELECT id FROM appointment_job_links WHERE appointment_id=? AND is_active=1')
        .bind(input.appointmentId).first();
      if (linked) return jsonError(c, 409, 'CONFLICT', 'This appointment is already linked to a job. Refresh and review the existing link.');
    }

    const shopExists = await c.env.DB.prepare(
      'SELECT id FROM shops WHERE id = ? AND is_active = 1',
    )
      .bind(writeScope.shopId)
      .first<{ id: string }>();

    if (!shopExists) {
      return jsonError(c, 404, 'NOT_FOUND', 'Selected shop does not exist or is inactive.');
    }

    const nowUtc = nowUtcIso();
    const businessDate = getBusinessDate(new Date(), c.env.TIMEZONE || 'Asia/Kolkata');
    const customerId = `cust_${crypto.randomUUID()}`;
    const vehicleId = `veh_${crypto.randomUUID()}`;
    const jobId = `job_${crypto.randomUUID()}`;
    const requestId = c.get('requestId');
    const statements = [
      c.env.DB.prepare(`INSERT INTO job_intake_identity_checks
        (id, registration_normalized, customer_name, confirmed_owner_id)
        VALUES (?, ?, ?, ?)`)
        .bind(crypto.randomUUID(), regNorm, input.customerName, input.confirmedDifferentCustomerOwnerId ?? null),
      c.env.DB.prepare(
        `INSERT INTO customers (id, name, created_at)
         SELECT ?, ?, ? WHERE NOT EXISTS (SELECT 1 FROM vehicles WHERE registration_normalized = ?)
           OR (? != '' AND lower(?) != 'walk-in customer' AND EXISTS (
             SELECT 1 FROM vehicles v JOIN customers cu ON cu.id = v.customer_id
             WHERE v.registration_normalized = ? AND lower(cu.name) != lower(?)
           ))`,
      ).bind(customerId, input.customerName || 'Walk-in customer', nowUtc, regNorm,
        input.customerName, input.customerName, regNorm, input.customerName),
      c.env.DB.prepare(
        `INSERT INTO vehicles (id, customer_id, registration_display, registration_normalized, make_model, segment, created_at)
         SELECT ?, id, ?, ?, ?, ?, ? FROM customers WHERE id = ?
           AND NOT EXISTS (SELECT 1 FROM vehicles WHERE registration_normalized = ?)`,
      ).bind(vehicleId, regDisplay, regNorm, input.makeModel, input.segment, nowUtc, customerId, regNorm),
    ];
    if (input.odometerKm !== undefined) {
      statements.push(
        c.env.DB.prepare(
          'UPDATE vehicles SET last_odometer_km = ? WHERE registration_normalized = ?',
        ).bind(input.odometerKm, regNorm),
      );
    }

    statements.push(
      c.env.DB.prepare(
        `INSERT INTO job_cards (
          id, job_number, shop_id, vehicle_id, customer_id, business_date, stage,
          complaint_summary, promised_at, is_overdue, estimated_total_paise,
          odometer_km, assigned_staff_name, intake_fuel_level, intake_belongings_json,
          created_by_user_id, created_at, updated_at
        ) SELECT ?, (SELECT COALESCE(MAX(job_number), 100) + 1 FROM job_cards WHERE shop_id = ?), ?,
            id, COALESCE((SELECT id FROM customers WHERE id = ?), customer_id), ?, 'CHECKED_IN', ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?
          FROM vehicles WHERE registration_normalized = ?`,
      ).bind(
        jobId,
        writeScope.shopId,
        writeScope.shopId,
        customerId,
        businessDate,
        input.complaintSummary,
        input.promisedAt,
        input.estimatedTotalPaise,
        input.odometerKm ?? null,
        input.assignedStaffName ?? null,
        input.fuelLevel ?? null,
        input.belongings === undefined ? null : JSON.stringify(input.belongings),
        actor.id,
        nowUtc,
        nowUtc,
        regNorm,
      ),
      ...(input.appointmentId ? [c.env.DB.prepare(`INSERT INTO appointment_job_links
        (id,appointment_id,job_id,shop_id,linked_by_user_id,created_at)
        VALUES (?,?,?,?,?,?)`).bind(crypto.randomUUID(), input.appointmentId, jobId, writeScope.shopId, actor.id, nowUtc),
        c.env.DB.prepare(`INSERT INTO audit_logs
          (id,request_id,shop_id,actor_user_id,action,entity_type,entity_id,created_at)
          SELECT ?,?,?,?,?, 'appointment_job_link', id, ? FROM appointment_job_links WHERE job_id=? AND is_active=1`)
          .bind(crypto.randomUUID(), requestId, writeScope.shopId, actor.id, 'LINK', nowUtc, jobId)] : []),
      c.env.DB.prepare(
        `INSERT INTO job_stage_history (
          id, job_id, shop_id, from_stage, to_stage, note, changed_by_user_id, created_at
        ) VALUES (?, ?, ?, NULL, 'CHECKED_IN', ?, ?, ?)`,
      ).bind(
        `jsh_${crypto.randomUUID()}`,
        jobId,
        writeScope.shopId,
        'Checked in at reception',
        actor.id,
        nowUtc,
      ),
      c.env.DB.prepare(
        `INSERT INTO audit_logs (
          id, request_id, shop_id, actor_user_id, action, entity_type, entity_id, payload_json, created_at
        ) SELECT ?, ?, shop_id, ?, 'CREATE', 'job_card', id,
            json_object('jobNumber', job_number, 'estimatedTotalPaise', estimated_total_paise, 'businessDate', business_date), ?
          FROM job_cards WHERE id = ?`,
      ).bind(
        `aud_${crypto.randomUUID()}`,
        requestId,
        actor.id,
        nowUtc,
        jobId,
      ),
      c.env.DB.prepare(
        `INSERT INTO idempotency_keys (
          id, idempotency_key, actor_user_id, route_key, request_hash, response_status, response_body, created_at
        ) SELECT ?, ?, ?, ?, ?, 201,
            json_object('data', json_object('job', json_object(
              'id', j.id, 'jobNumber', j.job_number, 'shopId', j.shop_id, 'stage', j.stage,
              'stageRevision', j.stage_revision, 'complaintSummary', j.complaint_summary,
              'promisedAt', j.promised_at, 'isOverdue', json(CASE WHEN (${overdueSql}) = 1 THEN 'true' ELSE 'false' END),
              'estimatedTotalPaise', j.estimated_total_paise, 'businessDate', j.business_date,
              'registrationDisplay', COALESCE(j.registration_display_snapshot, v.registration_display), 'registrationNormalized', v.registration_normalized,
              'makeModel', COALESCE(j.make_model_snapshot, v.make_model), 'customerName', COALESCE(j.customer_name_snapshot, cu.name), 'segment', v.segment,
              'odometerKm', j.odometer_km, 'assignedStaffName', j.assigned_staff_name,
              'fuelLevel', j.intake_fuel_level, 'belongings', json(j.intake_belongings_json)
            )), 'meta', json_object('requestId', ?, 'environment', ?, 'businessDate', j.business_date)), ?
          FROM job_cards j JOIN vehicles v ON v.id = j.vehicle_id
          JOIN customers cu ON cu.id = j.customer_id WHERE j.id = ?
          RETURNING response_body`,
      ).bind(
        `idem_${crypto.randomUUID()}`,
        idempotencyKey,
        actor.id,
        routeKey,
        requestHash,
        requestId,
        c.env.ENVIRONMENT || 'local',
        nowUtc,
        jobId,
      ),
    );

    let serializedResponse: string;
    try {
      const results = await c.env.DB.batch<{ response_body: string }>(statements);
      serializedResponse = results.at(-1)!.results[0]!.response_body;
    } catch (err) {
      // Handle concurrent replay on identical idempotency key cleanly.
      const raced = await findIdempotencyRecord(c.env.DB, idempotencyKey, actor.id, routeKey);
      if (raced) {
        if (raced.request_hash !== requestHash) {
          return jsonError(
            c,
            409,
            'IDEMPOTENCY_CONFLICT',
            'Idempotency-Key was reused with a different request payload.',
          );
        }
        c.header('x-idempotent-replay', 'true');
        return new Response(raced.response_body, {
          status: raced.response_status,
          headers: {
            'content-type': 'application/json; charset=UTF-8',
            'x-request-id': requestId,
            'x-idempotent-replay': 'true',
          },
        });
      }
      const detail = err instanceof Error ? err.message : '';
      if (detail.includes('JOB_CUSTOMER_CONFIRMATION_REQUIRED') || detail.includes('JOB_VEHICLE_OWNER_CHANGED')) {
        return jsonError(c, 409, 'CONFLICT', 'The vehicle belongs to a different customer or its owner changed. Find the vehicle and review the customer before retrying.');
      }
      if (input.appointmentId && /appointment_job_links|appointment job link scope or registration mismatch/.test(detail)) {
        return jsonError(c, 409, 'CONFLICT', 'The appointment changed or was linked by another intake. Refresh and review its current link.');
      }
      throw err;
    }

    return new Response(serializedResponse, {
      status: 201,
      headers: {
        'content-type': 'application/json; charset=UTF-8',
        'x-request-id': requestId,
      },
    });
  });

  // Cross-branch shared vehicle & customer directory search (reviewed F06 exception).
  app.get('/api/v1/vehicles/search', async (c) => {
    const rawQuery = (c.req.query('q') || '').trim();
    const normQuery = normalizeRegistration(rawQuery);
    const upperQuery = rawQuery.toUpperCase();
    const exactRegistration = c.req.query('registration_exact');
    const exactNormalized = exactRegistration === undefined ? '' : normalizeRegistration(exactRegistration);
    if (exactRegistration !== undefined &&
        (!/^[A-Za-z0-9 ]{4,18}$/.test(exactRegistration.trim()) || exactNormalized.length < 4)) {
      return jsonError(c, 400, 'VALIDATION_ERROR', 'Enter a valid registration.');
    }

    const { results } = await c.env.DB.prepare(
      `SELECT
        v.id,
        v.registration_display AS registrationDisplay,
        v.registration_normalized AS registrationNormalized,
        v.make_model AS makeModel,
        v.segment,
        v.fuel_type AS fuelType,
        v.transmission,
        v.last_odometer_km AS lastOdometerKm,
        cu.id AS customerId,
        cu.name AS customerName,
        COUNT(j.id) AS totalVisits,
        MAX(j.business_date) AS lastVisitDate
      FROM vehicles v
      JOIN customers cu ON cu.id = v.customer_id
      LEFT JOIN job_cards j ON j.vehicle_id = v.id
      WHERE ((? != '' AND v.registration_normalized = ?) OR
        (? = '' AND (? = '' OR v.registration_normalized LIKE ? OR UPPER(v.make_model) LIKE ? OR UPPER(cu.name) LIKE ?)))
      GROUP BY v.id
      ORDER BY lastVisitDate DESC, v.created_at DESC
      LIMIT 30`,
    )
      .bind(exactNormalized, exactNormalized, exactNormalized, rawQuery,
        `%${normQuery}%`, `%${upperQuery}%`, `%${upperQuery}%`)
      .all<Record<string, unknown>>();

    return jsonSuccess(c, { vehicles: results });
  });

  app.get('/api/v1/jobs/:id', async (c) => {
    const actor = c.get('actor');
    const jobId = c.req.param('id');

    const job = await c.env.DB.prepare(
      `SELECT
        j.id,
        j.job_number AS jobNumber,
        j.shop_id AS shopId,
        j.stage,
        j.stage_revision AS stageRevision,
        j.complaint_summary AS complaintSummary,
        j.promised_at AS promisedAt,
        ${overdueSql} AS isOverdue,
        j.estimated_total_paise AS estimatedTotalPaise,
        j.odometer_km AS odometerKm,
        j.assigned_staff_name AS assignedStaffName,
        j.intake_fuel_level AS fuelLevel,
        j.intake_belongings_json AS belongingsJson,
        j.business_date AS businessDate,
        v.id AS vehicleId,
        COALESCE(j.registration_display_snapshot, v.registration_display) AS registrationDisplay,
        v.registration_normalized AS registrationNormalized,
        COALESCE(j.make_model_snapshot, v.make_model) AS makeModel,
        v.segment,
        COALESCE(j.customer_name_snapshot, cu.name) AS customerName
      FROM job_cards j
      JOIN vehicles v ON v.id = j.vehicle_id
      JOIN customers cu ON cu.id = j.customer_id
      WHERE j.id = ?`,
    )
      .bind(jobId)
      .first<JobRow & { vehicleId: string; segment: string; odometerKm: number | null; assignedStaffName: string | null; fuelLevel: string | null; belongingsJson: string | null }>();

    if (!job) {
      return jsonError(c, 404, 'NOT_FOUND', 'Job card not found.');
    }

    const scope = resolveReadShopScope(actor, job.shopId);
    if (!scope.ok) {
      return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    }

    const { results: history } = await c.env.DB.prepare(
      `SELECT
        h.id,
        h.from_stage AS fromStage,
        h.to_stage AS toStage,
        h.note,
        h.created_at AS createdAt,
        u.display_name AS changedByName
      FROM job_stage_history h
      JOIN users_profiles u ON u.id = h.changed_by_user_id
      WHERE h.job_id = ?
      ORDER BY h.created_at DESC`,
    )
      .bind(jobId)
      .all<Record<string, unknown>>();

    const billing = await readJobBilling(c.env.DB, jobId);
    const workshop = await readWorkshopRecords(c.env.DB, jobId);
    return jsonSuccess(c, {
      job: { ...job, ...billing, ...workshop, belongings: job.belongingsJson === null ? null : JSON.parse(job.belongingsJson), isOverdue: job.isOverdue === 1 },
      stageHistory: history,
    });
  });

  app.patch('/api/v1/jobs/:id/stage', async (c) => {
    const actor = c.get('actor');
    const jobId = c.req.param('id');
    const idempotencyKey = c.req.header('idempotency-key')?.trim();
    if (!idempotencyKey) {
      return jsonError(
        c,
        400,
        'MISSING_IDEMPOTENCY_KEY',
        'Idempotency-Key header is required for stage updates.',
      );
    }

    const rawBody = await c.req.text();
    let parsedJson: unknown;
    try {
      parsedJson = JSON.parse(rawBody);
    } catch {
      return jsonError(c, 400, 'VALIDATION_ERROR', 'Request body must be valid JSON.');
    }

    const parsed = updateStageSchema.safeParse(parsedJson);
    if (!parsed.success) {
      return jsonError(c, 400, 'VALIDATION_ERROR', 'Invalid stage update payload.');
    }

    const routeKey = `PATCH:/api/v1/jobs/${jobId}/stage`;
    const requestHash = await hashRequestBody(rawBody);
    const existingIdem = await findIdempotencyRecord(
      c.env.DB,
      idempotencyKey,
      actor.id,
      routeKey,
    );
    if (existingIdem) {
      if (existingIdem.request_hash !== requestHash) {
        return jsonError(
          c,
          409,
          'IDEMPOTENCY_CONFLICT',
          'Idempotency-Key was reused with a different payload.',
        );
      }
      c.header('x-idempotent-replay', 'true');
      return new Response(existingIdem.response_body, {
        status: existingIdem.response_status,
        headers: {
          'content-type': 'application/json; charset=UTF-8',
          'x-request-id': c.get('requestId'),
          'x-idempotent-replay': 'true',
        },
      });
    }

    const existingJob = await c.env.DB.prepare(
      'SELECT id, shop_id, stage, stage_revision FROM job_cards WHERE id = ?',
    )
      .bind(jobId)
      .first<{ id: string; shop_id: string; stage: string; stage_revision: number }>();

    if (!existingJob) {
      return jsonError(c, 404, 'NOT_FOUND', 'Job card not found.');
    }

    const writeScope = resolveWriteShopScope(actor, existingJob.shop_id);
    if (!writeScope.ok) {
      return jsonError(c, 403, 'BRANCH_FORBIDDEN', writeScope.message);
    }

    const replayOrConflict = async () => {
      const raced = await findIdempotencyRecord(c.env.DB, idempotencyKey, actor.id, routeKey);
      if (!raced) return null;
      if (raced.request_hash !== requestHash) {
        return jsonError(c, 409, 'IDEMPOTENCY_CONFLICT', 'Idempotency-Key was reused with a different payload.');
      }
      return new Response(raced.response_body, {
        status: raced.response_status,
        headers: {
          'content-type': 'application/json; charset=UTF-8',
          'x-request-id': c.get('requestId'),
          'x-idempotent-replay': 'true',
        },
      });
    };
    const expectedRevision = parsed.data.expectedRevision ?? existingJob.stage_revision;
    if (expectedRevision !== existingJob.stage_revision) {
      return (await replayOrConflict()) ??
        jsonError(c, 409, 'CONFLICT', 'The job stage changed. Reload the job and review the current stage.');
    }
    const nextStage = parsed.data.stage;
    const clearOverdue =
      nextStage === 'READY_FOR_DELIVERY' || nextStage === 'DELIVERED_AND_CLOSED';
    const nowUtc = nowUtcIso();
    const requestId = c.get('requestId');
    const businessDate = getBusinessDate(new Date(), c.env.TIMEZONE || 'Asia/Kolkata');

    const responsePayload = {
      data: {
        jobId,
        shopId: existingJob.shop_id,
        previousStage: existingJob.stage,
        stage: nextStage,
        stageRevision: expectedRevision + 1,
        isOverdue: clearOverdue ? false : undefined,
      },
      meta: {
        requestId,
        environment: c.env.ENVIRONMENT || 'local',
        businessDate,
      },
    };
    const serializedResponse = JSON.stringify(responsePayload);
    const historyId = `jsh_${crypto.randomUUID()}`;
    const historyExists = 'EXISTS (SELECT 1 FROM job_stage_history WHERE id = ?)';
    try {
      const [history] = await c.env.DB.batch([
      c.env.DB.prepare(
        `INSERT INTO job_stage_history (
          id, job_id, shop_id, from_stage, to_stage, note, changed_by_user_id, created_at
        ) SELECT ?, id, shop_id, stage, ?, ?, ?, ? FROM job_cards
          WHERE id = ? AND shop_id = ? AND stage_revision = ?`,
      ).bind(
        historyId,
        nextStage,
        parsed.data.note ?? null,
        actor.id,
        nowUtc,
        jobId,
        existingJob.shop_id,
        expectedRevision,
      ),
      c.env.DB.prepare(
        `UPDATE job_cards SET stage = ?, stage_revision = stage_revision + 1,
           is_overdue = CASE WHEN ? THEN 0 ELSE is_overdue END, updated_at = ?
         WHERE id = ? AND ${historyExists}`,
      ).bind(nextStage, clearOverdue ? 1 : 0, nowUtc, jobId, historyId),
      c.env.DB.prepare(
        `INSERT INTO audit_logs (
           id, request_id, shop_id, actor_user_id, action, entity_type, entity_id, payload_json, created_at
         ) SELECT ?, ?, ?, ?, 'STAGE_CHANGE', 'job_card', ?, ?, ? WHERE ${historyExists}`,
      ).bind(
        `aud_${crypto.randomUUID()}`, requestId, existingJob.shop_id, actor.id, jobId,
        JSON.stringify({ fromStage: existingJob.stage, toStage: nextStage }), nowUtc, historyId,
      ),
      c.env.DB.prepare(
        `INSERT INTO idempotency_keys (
          id, idempotency_key, actor_user_id, route_key, request_hash, response_status, response_body, created_at
        ) SELECT ?, ?, ?, ?, ?, 200, ?, ? WHERE ${historyExists}`,
      ).bind(
        `idem_${crypto.randomUUID()}`,
        idempotencyKey,
        actor.id,
        routeKey,
        requestHash,
        serializedResponse,
        nowUtc,
        historyId,
      ),
      ]);
      if (history?.meta.changes !== 1) {
        return (await replayOrConflict()) ??
          jsonError(c, 409, 'CONFLICT', 'The job stage changed. Reload the job and review the current stage.');
      }
    } catch (error) {
      const replay = await replayOrConflict();
      if (replay) return replay;
      const message = error instanceof Error ? error.message : '';
      if (message.includes('DELIVERY_QUALITY_REQUIRED')) {
        return jsonError(c, 409, 'CONFLICT', 'Record a passing quality check before delivery.');
      }
      if (message.includes('DELIVERY_HANDOVER_REQUIRED')) {
        return jsonError(c, 409, 'CONFLICT', 'Record the handover before delivery.');
      }
      if (message.includes('JOB_PART_RESERVATIONS_OPEN')) {
        return jsonError(c, 409, 'CONFLICT', 'Issue or release all reserved parts before closing this job.');
      }
      throw error;
    }

    return new Response(serializedResponse, {
      status: 200,
      headers: {
        'content-type': 'application/json; charset=UTF-8',
        'x-request-id': requestId,
      },
    });
  });

  registerDirectoryRoutes(app);
  return app;
}
