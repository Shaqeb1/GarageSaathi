import { applyD1Migrations } from 'cloudflare:test';
import { env } from 'cloudflare:workers';
import { beforeAll, describe, expect, it } from 'vitest';
import { createApp } from '../src/app.js';
import { getBusinessDate } from '../src/lib/date.js';
import { sanitizeForLog } from '../src/lib/logger.js';
import app from '../src/index.js';
import seedSql from '../seeds/seed.sql?raw';

async function runSeedSql(db: D1Database, sqlText: string) {
  const withoutComments = sqlText
    .split(/\r?\n/)
    .filter((line) => !line.trimStart().startsWith('--'))
    .join('\n');
  const statements = withoutComments
    .split(';')
    .map((s) => s.trim())
    .filter((s) => s.length > 0);
  for (const stmt of statements) {
    await db.prepare(stmt).run();
  }
}

describe('Classic Automotive Worker Foundation (F01/F03/F07 baseline)', () => {
  beforeAll(async () => {
    await applyD1Migrations(env.DB, env.TEST_MIGRATIONS);
    // Verify migration application is idempotent on an already-migrated store.
    await applyD1Migrations(env.DB, env.TEST_MIGRATIONS);
    await runSeedSql(env.DB, seedSql);
    // Verify synthetic seed script is idempotent on existing data.
    await runSeedSql(env.DB, seedSql);
  });

  it('computes Asia/Kolkata business dates and redacts PII in logs', () => {
    // 19:00 UTC on Dec 7 is 00:30 IST on Dec 8.
    expect(getBusinessDate(new Date('2026-12-07T19:00:00.000Z'), 'Asia/Kolkata')).toBe('2026-12-08');

    const redacted = sanitizeForLog({
      requestId: 'req_123',
      authorization: 'Bearer secret',
      phone: '9876543210',
      nested: { email: 'test@example.com', shopId: 'shop_1' },
    }) as Record<string, unknown>;

    expect(redacted.authorization).toBe('[REDACTED]');
    expect(redacted.phone).toBe('[REDACTED]');
    expect((redacted.nested as Record<string, unknown>).email).toBe('[REDACTED]');
    expect((redacted.nested as Record<string, unknown>).shopId).toBe('shop_1');
  });

  it('returns /health with connected D1 and request ID', async () => {
    const res = await app.request('/health', {}, env);
    expect(res.status).toBe(200);
    expect(res.headers.get('x-request-id')).toMatch(/^req_/);
    const body = (await res.json()) as { data: { status: string; database: string; timezone: string } };
    expect(body.data.status).toBe('ok');
    expect(body.data.database).toBe('connected');
    expect(body.data.timezone).toBe('Asia/Kolkata');
  });

  it('rejects unauthenticated requests, disabled accounts, and dev auth in staging/prod', async () => {
    const unauth = await app.request('/api/v1/bootstrap', {}, env);
    expect(unauth.status).toBe(401);

    const disabled = await app.request(
      '/api/v1/bootstrap',
      { headers: { 'x-dev-user-id': 'usr_disabled_demo' } },
      env,
    );
    expect(disabled.status).toBe(403);
    const disabledBody = (await disabled.json()) as { error: { code: string } };
    expect(disabledBody.error.code).toBe('ACCOUNT_DISABLED');

    const misconfigured = await app.request(
      '/api/v1/bootstrap',
      { headers: { 'x-dev-user-id': 'usr_owner_demo' } },
      { ...env, ENVIRONMENT: 'staging', AUTH_MODE: 'dev' },
    );
    expect(misconfigured.status).toBe(500);
    const misconfigBody = (await misconfigured.json()) as { error: { code: string } };
    expect(misconfigBody.error.code).toBe('CONFIG_ERROR');
  });

  it('verifies Firebase JWT path when AUTH_MODE=firebase', async () => {
    const firebaseApp = createApp({
      tokenVerifier: async (token, projectId) => {
        if (token === 'valid-owner-jwt' && projectId === 'classic-automotive-staging') {
          return { uid: 'dev-owner-uid' };
        }
        throw new Error('bad token');
      },
    });
    const stagingEnv = {
      ...env,
      ENVIRONMENT: 'staging',
      AUTH_MODE: 'firebase',
      FIREBASE_PROJECT_ID: 'classic-automotive-staging',
    };

    const badRes = await firebaseApp.request(
      '/api/v1/bootstrap',
      { headers: { Authorization: 'Bearer tampered' } },
      stagingEnv,
    );
    expect(badRes.status).toBe(401);

    const okRes = await firebaseApp.request(
      '/api/v1/bootstrap',
      { headers: { Authorization: 'Bearer valid-owner-jwt' } },
      stagingEnv,
    );
    expect(okRes.status).toBe(200);
    const body = (await okRes.json()) as { data: { actor: { id: string; role: string } } };
    expect(body.data.actor.id).toBe('usr_owner_demo');
    expect(body.data.actor.role).toBe('OWNER_ADMIN');
  });

  it('enforces branch isolation for SHOP_MANAGER vs OWNER_ADMIN', async () => {
    const mgrBootstrap = await app.request(
      '/api/v1/bootstrap',
      { headers: { 'x-dev-user-id': 'usr_mgr_shop1' } },
      env,
    );
    expect(mgrBootstrap.status).toBe(200);
    const mgrData = (await mgrBootstrap.json()) as {
      data: { canSelectAllBranches: boolean; branches: Array<{ id: string }> };
    };
    expect(mgrData.data.canSelectAllBranches).toBe(false);
    expect(mgrData.data.branches.map((b) => b.id)).toEqual(['shop_1']);

    const crossShopOverview = await app.request(
      '/api/v1/overview?shop_id=shop_2',
      { headers: { 'x-dev-user-id': 'usr_mgr_shop1' } },
      env,
    );
    expect(crossShopOverview.status).toBe(403);

    const allShopManagerOverview = await app.request(
      '/api/v1/overview?shop_id=all',
      { headers: { 'x-dev-user-id': 'usr_mgr_shop1' } },
      env,
    );
    expect(allShopManagerOverview.status).toBe(403);

    const ownerAllOverview = await app.request(
      '/api/v1/overview?shop_id=all&business_date=2026-12-07',
      { headers: { 'x-dev-user-id': 'usr_owner_demo' } },
      env,
    );
    expect(ownerAllOverview.status).toBe(200);
    const ownerOverviewData = (await ownerAllOverview.json()) as {
      data: { kpis: { expectedDrawerPaise: number; openingPaise: number; cashCollectedPaise: number; cashExpensesPaise: number } };
    };
    expect(ownerOverviewData.data.kpis.expectedDrawerPaise).toBe(
      ownerOverviewData.data.kpis.openingPaise +
        ownerOverviewData.data.kpis.cashCollectedPaise -
        ownerOverviewData.data.kpis.cashExpensesPaise,
    );
  });

  it('supports registration suffix search and idempotent job intake with audit logs', async () => {
    const searchRes = await app.request(
      '/api/v1/jobs?shop_id=shop_1&q=4281',
      { headers: { 'x-dev-user-id': 'usr_mgr_shop1' } },
      env,
    );
    expect(searchRes.status).toBe(200);
    const searchData = (await searchRes.json()) as { data: { jobs: Array<{ registrationNormalized: string }> } };
    expect(searchData.data.jobs.some((j) => j.registrationNormalized === 'MH02DK4281')).toBe(true);

    // Missing Idempotency-Key fails
    const noKeyRes = await app.request(
      '/api/v1/jobs',
      {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-dev-user-id': 'usr_mgr_shop1',
        },
        body: JSON.stringify({
          shopId: 'shop_1',
          registration: 'MH02 ZZ 9901',
          makeModel: 'Maruti Suzuki WagonR',
          complaintSummary: 'Clutch vibration',
          estimatedTotalPaise: 320000,
        }),
      },
      env,
    );
    expect(noKeyRes.status).toBe(400);

    // Cross-branch write fails for Shop 1 manager
    const forbiddenWrite = await app.request(
      '/api/v1/jobs',
      {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-dev-user-id': 'usr_mgr_shop1',
          'idempotency-key': 'idem-cross-branch-1',
        },
        body: JSON.stringify({
          shopId: 'shop_2',
          registration: 'MH02 ZZ 9901',
          makeModel: 'Maruti Suzuki WagonR',
          complaintSummary: 'Clutch vibration',
          estimatedTotalPaise: 320000,
        }),
      },
      env,
    );
    expect(forbiddenWrite.status).toBe(403);

    const payload = JSON.stringify({
      shopId: 'shop_1',
      registration: 'MH02 ZZ 9901',
      makeModel: 'Maruti Suzuki WagonR',
      segment: 'HATCHBACK',
      customerName: 'Synthetic Driver',
      complaintSummary: 'Clutch vibration',
      estimatedTotalPaise: 320000,
    });

    const firstCreate = await app.request(
      '/api/v1/jobs',
      {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-dev-user-id': 'usr_mgr_shop1',
          'idempotency-key': 'idem-job-create-1',
        },
        body: payload,
      },
      env,
    );
    expect(firstCreate.status).toBe(201);
    const firstJson = (await firstCreate.json()) as { data: { job: { id: string; jobNumber: number } } };

    // Replay same Idempotency-Key + payload
    const replayCreate = await app.request(
      '/api/v1/jobs',
      {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-dev-user-id': 'usr_mgr_shop1',
          'idempotency-key': 'idem-job-create-1',
        },
        body: payload,
      },
      env,
    );
    expect(replayCreate.status).toBe(201);
    expect(replayCreate.headers.get('x-idempotent-replay')).toBe('true');
    const replayJson = (await replayCreate.json()) as { data: { job: { id: string; jobNumber: number } } };
    expect(replayJson.data.job.id).toBe(firstJson.data.job.id);
    expect(replayJson.data.job.jobNumber).toBe(firstJson.data.job.jobNumber);

    // Mismatched payload with same Idempotency-Key returns 409
    const conflictCreate = await app.request(
      '/api/v1/jobs',
      {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-dev-user-id': 'usr_mgr_shop1',
          'idempotency-key': 'idem-job-create-1',
        },
        body: JSON.stringify({
          shopId: 'shop_1',
          registration: 'MH02 ZZ 9901',
          makeModel: 'Maruti Suzuki WagonR',
          complaintSummary: 'Different complaint',
          estimatedTotalPaise: 450000,
        }),
      },
      env,
    );
    expect(conflictCreate.status).toBe(409);

    // Verify audit log recorded exactly once for the job
    const auditRows = await env.DB.prepare(
      "SELECT COUNT(*) AS cnt FROM audit_logs WHERE entity_type = 'job_card' AND entity_id = ?",
    )
      .bind(firstJson.data.job.id)
      .first<{ cnt: number }>();
    expect(auditRows?.cnt).toBe(1);
  });
});
