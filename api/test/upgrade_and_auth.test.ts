import { applyD1Migrations } from 'cloudflare:test';
import { env } from 'cloudflare:workers';
import { createLocalJWKSet, exportJWK, generateKeyPair, SignJWT } from 'jose';
import { describe, expect, it } from 'vitest';
import { createApp } from '../src/app.js';
import { verifyFirebaseIdTokenWithKeySet } from '../src/lib/auth.js';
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

describe('Upgrade migration (0001 -> 0002), RS256 Firebase JWT, and stage transitions', () => {
  it('upgrades a populated 0001 database cleanly to 0002 preserving existing data', async () => {
    const m1 = env.TEST_MIGRATIONS.filter((m) => m.name.startsWith('0001_'));
    const m2 = env.TEST_MIGRATIONS.filter((m) => m.name.startsWith('0002_'));
    expect(m1.length).toBe(1);
    expect(m2.length).toBe(1);

    // 1. Apply 0001 only and populate existing records
    await applyD1Migrations(env.DB, m1);
    await runSeedSql(env.DB, seedSql);

    const beforeCount = await env.DB.prepare('SELECT COUNT(*) AS cnt FROM job_cards').first<{
      cnt: number;
    }>();
    expect(beforeCount?.cnt).toBe(6);

    // 2. Apply 0002 upgrade migration on top of populated 0001 store
    await applyD1Migrations(env.DB, m2);

    const afterCount = await env.DB.prepare('SELECT COUNT(*) AS cnt FROM job_cards').first<{
      cnt: number;
    }>();
    expect(afterCount?.cnt).toBe(6);

    const upgradedVehicle = await env.DB.prepare(
      'SELECT fuel_type, transmission FROM vehicles WHERE id = ?',
    )
      .bind('veh_demo_1')
      .first<{ fuel_type: string; transmission: string }>();
    expect(upgradedVehicle?.fuel_type).toBe('PETROL');
    expect(upgradedVehicle?.transmission).toBe('MANUAL');
  });

  it('verifies real RS256 Firebase-shaped JWT signatures, issuer, audience, and expiry', async () => {
    const { publicKey, privateKey } = await generateKeyPair('RS256');
    const jwk = await exportJWK(publicKey);
    jwk.kid = 'test-key-1';
    jwk.alg = 'RS256';
    jwk.use = 'sig';
    const localJwks = createLocalJWKSet({ keys: [jwk] });

    const projectId = 'classic-automotive-staging';
    const rsApp = createApp({
      tokenVerifier: (token, pid) => verifyFirebaseIdTokenWithKeySet(token, pid, localJwks),
    });
    const stagingEnv = {
      ...env,
      ENVIRONMENT: 'staging',
      AUTH_MODE: 'firebase',
      FIREBASE_PROJECT_ID: projectId,
    };

    const signToken = (claims: {
      sub: string;
      aud: string;
      iss: string;
      expOffsetSec: number;
    }) =>
      new SignJWT({})
        .setProtectedHeader({ alg: 'RS256', kid: 'test-key-1' })
        .setSubject(claims.sub)
        .setAudience(claims.aud)
        .setIssuer(claims.iss)
        .setIssuedAt()
        .setExpirationTime(Math.floor(Date.now() / 1000) + claims.expOffsetSec)
        .sign(privateKey);

    const validJwt = await signToken({
      sub: 'dev-owner-uid',
      aud: projectId,
      iss: `https://securetoken.google.com/${projectId}`,
      expOffsetSec: 300,
    });
    const okRes = await rsApp.request(
      '/api/v1/bootstrap',
      { headers: { Authorization: `Bearer ${validJwt}` } },
      stagingEnv,
    );
    expect(okRes.status).toBe(200);

    const expiredJwt = await signToken({
      sub: 'dev-owner-uid',
      aud: projectId,
      iss: `https://securetoken.google.com/${projectId}`,
      expOffsetSec: -60,
    });
    expect(
      (
        await rsApp.request(
          '/api/v1/bootstrap',
          { headers: { Authorization: `Bearer ${expiredJwt}` } },
          stagingEnv,
        )
      ).status,
    ).toBe(401);

    const wrongAudJwt = await signToken({
      sub: 'dev-owner-uid',
      aud: 'other-firebase-project',
      iss: `https://securetoken.google.com/${projectId}`,
      expOffsetSec: 300,
    });
    expect(
      (
        await rsApp.request(
          '/api/v1/bootstrap',
          { headers: { Authorization: `Bearer ${wrongAudJwt}` } },
          stagingEnv,
        )
      ).status,
    ).toBe(401);
  });

  it('supports shared cross-branch vehicle lookup, branch-scoped job detail, and idempotent stage transitions', async () => {
    await applyD1Migrations(env.DB, env.TEST_MIGRATIONS);
    // Manager at Shop 1 can look up a vehicle originally serviced at Shop 2 without duplicating it
    const searchRes = await app.request(
      '/api/v1/vehicles/search?q=1542',
      { headers: { 'x-dev-user-id': 'usr_mgr_shop1' } },
      env,
    );
    expect(searchRes.status).toBe(200);
    const searchJson = (await searchRes.json()) as {
      data: { vehicles: Array<{ id: string; registrationNormalized: string; totalVisits: number }> };
    };
    expect(searchJson.data.vehicles[0]?.registrationNormalized).toBe('MH04JM1542');
    expect(searchJson.data.vehicles[0]?.totalVisits).toBe(1);

    // Creating a new job at Shop 1 for MH04 JM 1542 reuses veh_demo_5 instead of creating a duplicate vehicle
    const beforeVehicleCount = await env.DB.prepare('SELECT COUNT(*) AS cnt FROM vehicles').first<{
      cnt: number;
    }>();
    const createReturnJob = await app.request(
      '/api/v1/jobs',
      {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-dev-user-id': 'usr_mgr_shop1',
          'idempotency-key': 'idem-return-veh-1',
        },
        body: JSON.stringify({
          shopId: 'shop_1',
          registration: 'MH04 JM 1542',
          makeModel: 'Mahindra XUV 3XO',
          complaintSummary: 'Follow-up wheel alignment',
          odometerKm: 18450,
          estimatedTotalPaise: 120000,
        }),
      },
      env,
    );
    expect(createReturnJob.status).toBe(201);
    const afterVehicleCount = await env.DB.prepare('SELECT COUNT(*) AS cnt FROM vehicles').first<{
      cnt: number;
    }>();
    expect(afterVehicleCount?.cnt).toBe(beforeVehicleCount?.cnt);

    // Cross-branch job detail read is forbidden for Shop 1 manager
    const crossJobDetail = await app.request(
      '/api/v1/jobs/job_demo_189',
      { headers: { 'x-dev-user-id': 'usr_mgr_shop1' } },
      env,
    );
    expect(crossJobDetail.status).toBe(403);

    // Cross-branch stage write is forbidden for Shop 1 manager
    const crossStageWrite = await app.request(
      '/api/v1/jobs/job_demo_189/stage',
      {
        method: 'PATCH',
        headers: {
          'content-type': 'application/json',
          'x-dev-user-id': 'usr_mgr_shop1',
          'idempotency-key': 'idem-cross-stage-1',
        },
        body: JSON.stringify({ stage: 'READY_FOR_DELIVERY' }),
      },
      env,
    );
    expect(crossStageWrite.status).toBe(403);

    // Authorized stage update clears overdue flag, records stage history, and replays idempotently
    const stageBody = JSON.stringify({
      stage: 'READY_FOR_DELIVERY',
      note: 'Brake pads fitted and road tested',
    });
    const stageRes = await app.request(
      '/api/v1/jobs/job_demo_184/stage',
      {
        method: 'PATCH',
        headers: {
          'content-type': 'application/json',
          'x-dev-user-id': 'usr_mgr_shop1',
          'idempotency-key': 'idem-stage-184-ready',
        },
        body: stageBody,
      },
      env,
    );
    expect(stageRes.status).toBe(200);

    const replayStageRes = await app.request(
      '/api/v1/jobs/job_demo_184/stage',
      {
        method: 'PATCH',
        headers: {
          'content-type': 'application/json',
          'x-dev-user-id': 'usr_mgr_shop1',
          'idempotency-key': 'idem-stage-184-ready',
        },
        body: stageBody,
      },
      env,
    );
    expect(replayStageRes.status).toBe(200);
    expect(replayStageRes.headers.get('x-idempotent-replay')).toBe('true');

    const detailRes = await app.request(
      '/api/v1/jobs/job_demo_184',
      { headers: { 'x-dev-user-id': 'usr_mgr_shop1' } },
      env,
    );
    expect(detailRes.status).toBe(200);
    const detailJson = (await detailRes.json()) as {
      data: {
        job: { stage: string; isOverdue: boolean };
        stageHistory: Array<{ toStage: string; note: string | null }>;
      };
    };
    expect(detailJson.data.job.stage).toBe('READY_FOR_DELIVERY');
    expect(detailJson.data.job.isOverdue).toBe(false);
    expect(detailJson.data.stageHistory.length).toBe(1);
    expect(detailJson.data.stageHistory[0]?.toStage).toBe('READY_FOR_DELIVERY');
  });
});
