import { applyD1Migrations } from 'cloudflare:test';
import { env } from 'cloudflare:workers';
import { beforeAll, describe, expect, it } from 'vitest';
import app from '../src/index.js';
import seedSql from '../seeds/seed.sql?raw';

beforeAll(async () => {
  await applyD1Migrations(env.DB, env.TEST_MIGRATIONS);
  const statements = seedSql
    .split(/\r?\n/)
    .filter(line => !line.trimStart().startsWith('--'))
    .join('\n')
    .split(';')
    .map(statement => statement.trim())
    .filter(Boolean);
  for (const statement of statements) await env.DB.prepare(statement).run();
});

function request(path: string, key: string, body?: unknown, actor = 'usr_owner_demo') {
  return app.request(path, {
    method: body === undefined ? 'GET' : 'POST',
    headers: {
      'x-dev-user-id': actor,
      'idempotency-key': key,
      ...(body === undefined ? {} : { 'content-type': 'application/json' }),
    },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  }, env);
}

async function billingCounts() {
  const tables = ['invoices', 'invoice_payments', 'wash_payments', 'opening_due_payments', 'cash_expenses'];
  const counts: Record<string, number> = {};
  for (const table of tables) {
    const row = await env.DB.prepare(`SELECT COUNT(*) AS count FROM ${table}`).first<{count: number}>();
    counts[table] = row?.count ?? 0;
  }
  return counts;
}

describe('fleet manual terms and invoice-responsibility notes', () => {
  it('enforces branch scope, idempotency, append-only correction, and no billing effects', async () => {
    const beforeBilling = await billingCounts();
    const fleetName = `Phase 9 fleet ${Date.now()}`;
    const deniedCreate = await request('/api/v1/fleets', 'fleet-note-denied-create', {
      shopId: 'shop_1', name: fleetName, contactName: 'Branch contact', phone: '', vehicleRegistrations: [],
    }, 'usr_mgr_shop2');
    expect(deniedCreate.status).toBe(403);

    const created = await request('/api/v1/fleets', 'fleet-note-create', {
      shopId: 'shop_1', name: fleetName, contactName: 'Branch contact', phone: '', vehicleRegistrations: [],
    });
    expect(created.status).toBe(201);
    const createdJson = await created.json<{data: {fleet: {id: string}}}>();
    const fleetId = createdJson.data.fleet.id;

    const crossBranchRead = await request(`/api/v1/fleets/${fleetId}/manual-notes`, 'fleet-note-cross-read', undefined, 'usr_mgr_shop2');
    expect(crossBranchRead.status).toBe(403);
    const crossBranchWrite = await request(`/api/v1/fleets/${fleetId}/manual-notes`, 'fleet-note-cross-write', {
      category: 'COMMERCIAL_TERMS', note: 'This must not cross branch scope.',
    }, 'usr_mgr_shop2');
    expect(crossBranchWrite.status).toBe(403);

    const noteBody = { category: 'COMMERCIAL_TERMS', note: 'Manual terms reference: owner review required.' };
    const saved = await request(`/api/v1/fleets/${fleetId}/manual-notes`, 'fleet-note-save', noteBody);
    expect(saved.status).toBe(201);
    const replay = await request(`/api/v1/fleets/${fleetId}/manual-notes`, 'fleet-note-save', noteBody);
    expect(replay.status).toBe(201);
    expect(replay.headers.get('x-idempotent-replay')).toBe('true');
    const records = await env.DB.prepare(
      `SELECT COUNT(*) AS count FROM fleet_account_manual_notes WHERE fleet_account_id=? AND action='RECORD'`,
    ).bind(fleetId).first<{count: number}>();
    expect(records?.count).toBe(1);

    const savedJson = await saved.json<{data: {note: {id: string}}}>();
    const noteId = savedJson.data.note.id;
    const voidBody = { reason: 'Corrected the manually entered terms reference.' };
    const corrected = await request(`/api/v1/fleets/${fleetId}/manual-notes/${noteId}/void`, 'fleet-note-void', voidBody);
    expect(corrected.status).toBe(200);
    const voidReplay = await request(`/api/v1/fleets/${fleetId}/manual-notes/${noteId}/void`, 'fleet-note-void', voidBody);
    expect(voidReplay.status).toBe(200);
    expect(voidReplay.headers.get('x-idempotent-replay')).toBe('true');
    const duplicateCorrection = await request(`/api/v1/fleets/${fleetId}/manual-notes/${noteId}/void`, 'fleet-note-void-again', voidBody);
    expect(duplicateCorrection.status).toBe(409);

    const history = await (await request(`/api/v1/fleets/${fleetId}/manual-notes`, 'fleet-note-history')).json<{
      data: {notes: Array<{id: string; action: string; voidId: string | null; note: string}>}
    }>();
    expect(history.data.notes).toHaveLength(1);
    expect(history.data.notes[0]).toMatchObject({ id: noteId, action: 'RECORD', note: noteBody.note });
    expect(history.data.notes[0]?.voidId).toBeTruthy();

    let updateRejected = false;
    try {
      await env.DB.prepare('UPDATE fleet_account_manual_notes SET note=? WHERE id=?')
        .bind('Illegal update', noteId).run();
    } catch (_) { updateRejected = true; }
    expect(updateRejected).toBe(true);

    const afterBilling = await billingCounts();
    expect(afterBilling).toEqual(beforeBilling);
  });
});
