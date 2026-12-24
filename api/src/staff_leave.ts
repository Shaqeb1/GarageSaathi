import type { Hono } from 'hono';
import { z } from 'zod';
import { audit, command, finish } from './billing.js';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
const validDate = (value: string) => {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const date = new Date(`${value}T00:00:00.000Z`);
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0, 10) === value;
};
const requestSchema = z.object({
  shopId: z.string().trim().min(1),
  employeeId: z.string().trim().min(1),
  startDate: z.string().refine(validDate, 'Enter a real calendar date (YYYY-MM-DD).'),
  endDate: z.string().refine(validDate, 'Enter a real calendar date (YYYY-MM-DD).'),
  reason: z.string().trim().min(1).max(500),
}).refine(input => input.endDate >= input.startDate, { path: ['endDate'], message: 'End date must be on or after the start date.' });
const decisionSchema = z.object({
  expectedRevision: z.number().int().nonnegative(),
  note: z.string().trim().max(300).default(''),
});
const rosterTime = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/);
const rosterFields = {
  shiftDate: z.string().refine(validDate), startsAt: rosterTime, endsAt: rosterTime,
  note: z.string().trim().max(300).default(''),
};
const rosterCreate = z.object({ shopId: z.string().trim().min(1), employeeId: z.string().trim().min(1), ...rosterFields })
  .refine(input => input.endsAt !== input.startsAt);
const rosterRevise = z.object({ expectedRevision: z.number().int().positive(), status: z.enum(['PLANNED', 'CANCELLED']), ...rosterFields })
  .refine(input => input.endsAt !== input.startsAt);

export function registerStaffLeaveRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/staff/roster', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const date = c.req.query('date');
    if (!date || !validDate(date)) return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose a real calendar date.');
    const { results } = await c.env.DB.prepare(`SELECT r.assignment_id AS id, r.revision, r.shop_id AS shopId,
      r.employee_id AS employeeId, e.name AS employeeName, r.shift_date AS shiftDate, r.starts_at AS startsAt,
      r.ends_at AS endsAt, CASE WHEN r.ends_at < r.starts_at THEN 1 ELSE 0 END AS endsNextDay,
      r.status, r.note, r.created_at AS recordedAt, u.display_name AS recordedBy
      FROM staff_roster_events r JOIN employees e ON e.id=r.employee_id JOIN users_profiles u ON u.id=r.created_by
      WHERE (?1 IS NULL OR r.shop_id=?1) AND (r.shift_date=?2 OR
        (r.shift_date=date(?2, '-1 day') AND r.ends_at < r.starts_at)) AND r.revision =
        (SELECT MAX(revision) FROM staff_roster_events WHERE assignment_id=r.assignment_id)
      ORDER BY r.shift_date, r.starts_at, e.name, r.assignment_id LIMIT 200`).bind(scope.shopId, date).all();
    return jsonSuccess(c, { assignments: results, limit: 200 });
  });
  app.get('/api/v1/staff/roster/:id/history', async c => {
    const id = c.req.param('id');
    const assignment = await c.env.DB.prepare('SELECT shop_id AS shopId FROM staff_roster_events WHERE assignment_id=? ORDER BY revision DESC LIMIT 1')
      .bind(id).first<{shopId:string}>();
    if (!assignment) return jsonError(c, 404, 'NOT_FOUND', 'Shift assignment not found.');
    const scope = resolveReadShopScope(c.get('actor'), assignment.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT r.revision, r.shift_date AS shiftDate, r.starts_at AS startsAt,
      r.ends_at AS endsAt, CASE WHEN r.ends_at < r.starts_at THEN 1 ELSE 0 END AS endsNextDay,
      r.status, r.note, r.created_at AS recordedAt, u.display_name AS recordedBy
      FROM staff_roster_events r JOIN users_profiles u ON u.id=r.created_by WHERE r.assignment_id=?
      ORDER BY r.revision DESC LIMIT 100`).bind(id).all();
    return jsonSuccess(c, { history: results });
  });
  app.post('/api/v1/staff/roster', async c => {
    try { return await command(c, rosterCreate, async (input, write) => {
      const scope = resolveWriteShopScope(c.get('actor'), input.shopId);
      if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
      const id = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(`INSERT INTO staff_roster_events (id, assignment_id, revision, shop_id, employee_id,
          shift_date, starts_at, ends_at, status, note, created_at, created_by, recorded_business_date) VALUES (?, ?, 1, ?, ?, ?, ?, ?, 'PLANNED', ?, ?, ?, ?)`)
          .bind(crypto.randomUUID(), id, scope.shopId, input.employeeId, input.shiftDate, input.startsAt, input.endsAt, input.note, write.at, c.get('actor').id, write.date),
        audit(c, write, scope.shopId, 'CREATE', 'staff_roster', id),
      ], { id, revision: 1, status: 'PLANNED' });
    }); } catch (error) {
      if (error instanceof Error && error.message.includes('ROSTER_OVERLAP')) return jsonError(c, 409, 'SHIFT_OVERLAP', 'This employee already has a planned shift at an overlapping time.');
      if (error instanceof Error && (error.message.includes('ROSTER_SCOPE') || error.message.includes('ROSTER_STALE'))) return jsonError(c, 409, 'CONFLICT', 'Employee availability or shift changed. Refresh and retry.');
      throw error;
    }
  });
  app.post('/api/v1/staff/roster/:id/revise', async c => {
    try { return await command(c, rosterRevise, async (input, write) => {
      const id = c.req.param('id');
      const current = await c.env.DB.prepare(`SELECT shop_id AS shopId, employee_id AS employeeId FROM staff_roster_events
        WHERE assignment_id=? ORDER BY revision DESC LIMIT 1`).bind(id).first<{shopId:string;employeeId:string}>();
      if (!current) return jsonError(c, 404, 'NOT_FOUND', 'Shift assignment not found.');
      const scope = resolveWriteShopScope(c.get('actor'), current.shopId);
      if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
      return finish(c, write, [
        c.env.DB.prepare(`INSERT INTO staff_roster_events (id, assignment_id, revision, shop_id, employee_id,
          shift_date, starts_at, ends_at, status, note, created_at, created_by, recorded_business_date) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`)
          .bind(crypto.randomUUID(), id, input.expectedRevision + 1, current.shopId, current.employeeId,
            input.shiftDate, input.startsAt, input.endsAt, input.status, input.note, write.at, c.get('actor').id, write.date),
        audit(c, write, scope.shopId, input.status === 'CANCELLED' ? 'CANCEL' : 'CORRECT', 'staff_roster', id),
      ], { id, revision: input.expectedRevision + 1, status: input.status });
    }); } catch (error) {
      if (error instanceof Error && error.message.includes('ROSTER_OVERLAP')) return jsonError(c, 409, 'SHIFT_OVERLAP', 'This employee already has a planned shift at an overlapping time.');
      if (error instanceof Error && error.message.includes('ROSTER_DEPARTED')) return jsonError(c, 409, 'ROSTER_DEPARTED', 'Future plans cannot be assigned or rescheduled after the employee leaves this branch or becomes inactive. You can cancel the existing plan.');
      if (error instanceof Error && (error.message.includes('ROSTER_SCOPE') || error.message.includes('ROSTER_STALE'))) return jsonError(c, 409, 'CONFLICT', 'Employee availability or shift changed. Refresh and retry.');
      throw error;
    }
  });
  app.get('/api/v1/leave-requests', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(`SELECT l.id, l.employee_id AS employeeId,
      e.name AS employeeName, e.role_title AS roleTitle, l.shop_id AS shopId,
      l.start_date AS startDate, l.end_date AS endDate, l.reason, l.status,
      l.revision, l.decision_note AS decisionNote, l.created_at AS createdAt,
      cu.display_name AS createdByName, l.decided_at AS decidedAt,
      du.display_name AS decidedByName
      FROM employee_leave_requests l JOIN employees e ON e.id = l.employee_id
      JOIN users_profiles cu ON cu.id = l.created_by
      LEFT JOIN users_profiles du ON du.id = l.decided_by
      WHERE (?1 IS NULL OR l.shop_id = ?1)
      ORDER BY CASE l.status WHEN 'REQUESTED' THEN 0 ELSE 1 END, l.start_date DESC, l.created_at DESC
      LIMIT 300`).bind(scope.shopId).all();
    return jsonSuccess(c, { leaveRequests: results });
  });

  app.post('/api/v1/leave-requests', async c => {
    try { return await command(c, requestSchema, async (input, write) => {
    const scope = resolveWriteShopScope(c.get('actor'), input.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const employee = await c.env.DB.prepare(`SELECT id FROM employees
      WHERE id = ? AND shop_id = ? AND active = 1`)
      .bind(input.employeeId, scope.shopId).first<{ id: string }>();
    if (!employee) return jsonError(c, 404, 'NOT_FOUND', 'Active employee not found in this branch.');
    const id = crypto.randomUUID();
    return finish(c, write, [
      c.env.DB.prepare(`INSERT INTO employee_leave_requests
        (id, employee_id, shop_id, start_date, end_date, reason, status, revision, created_at, created_by)
        VALUES (?, ?, ?, ?, ?, ?, 'REQUESTED', 0, ?, ?)`)
        .bind(id, employee.id, scope.shopId, input.startDate, input.endDate, input.reason, write.at, c.get('actor').id),
      audit(c, write, scope.shopId, 'CREATE', 'employee_leave_request', id),
    ], { id, status: 'REQUESTED', revision: 0 });
    }); } catch (error) {
      const message = error instanceof Error ? error.message : '';
      if (message.includes('LEAVE_EMPLOYEE_SCOPE')) return jsonError(c, 409, 'CONFLICT', 'The employee branch or active status changed. Refresh the staff roster.');
      throw error;
    }
  });

  const decide = (status: 'APPROVED' | 'REJECTED') => async (c: Parameters<typeof command>[0]) => {
    if (c.get('actor').role !== 'OWNER_ADMIN') {
      return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can approve or reject leave requests.');
    }
    const id = c.req.param('id') || '';
    if (!id) return jsonError(c, 404, 'NOT_FOUND', 'Leave request not found.');
    const leave = await c.env.DB.prepare('SELECT shop_id AS shopId FROM employee_leave_requests WHERE id = ?')
      .bind(id).first<{ shopId: string }>();
    if (!leave) return jsonError(c, 404, 'NOT_FOUND', 'Leave request not found.');
    try {
      return await command(c, decisionSchema, async (input, write) => {
        const decisionId = crypto.randomUUID();
        return finish(c, write, [
          c.env.DB.prepare(`INSERT INTO employee_leave_decisions
            (id, leave_request_id, expected_revision, action, note, created_at, created_by)
            VALUES (?, ?, ?, ?, ?, ?, ?)`)
            .bind(decisionId, id, input.expectedRevision, status, input.note, write.at, c.get('actor').id),
          audit(c, write, leave.shopId, status, 'employee_leave_request', id),
        ], { id, status, revision: input.expectedRevision + 1 });
      });
    } catch (error) {
      const message = error instanceof Error ? error.message : '';
      if (message.includes('LEAVE_STALE') || message.includes('UNIQUE constraint failed: employee_leave_decisions.leave_request_id')) {
        return jsonError(c, 409, 'CONFLICT', 'This leave request changed. Refresh the roster before deciding.');
      }
      if (message.includes('LEAVE_OWNER_REQUIRED')) return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can approve or reject leave requests.');
      throw error;
    }
  };

  app.post('/api/v1/leave-requests/:id/approve', decide('APPROVED'));
  app.post('/api/v1/leave-requests/:id/reject', decide('REJECTED'));
}
