import type { Hono } from 'hono';
import { z } from 'zod';
import { audit, command, finish } from './billing.js';
import { resolveReadShopScope, resolveWriteShopScope } from './lib/auth.js';
import { getBusinessDate } from './lib/date.js';
import { jsonError, jsonSuccess } from './lib/response.js';
import type { AppVariables, Env } from './types.js';

type Bindings = { Bindings: Env; Variables: AppVariables };
const employeeSchema = z.object({ shopId: z.string().trim().min(1), name: z.string().trim().min(1).max(80), roleTitle: z.string().trim().min(1).max(80) });
const editSchema = z.object({ expectedVersion: z.number().int().nonnegative(), name: z.string().trim().min(1).max(80), roleTitle: z.string().trim().min(1).max(80), active: z.boolean() });
const taskSchema = z.object({ employeeId: z.string().min(1), description: z.string().trim().min(1).max(200) });
const attendanceSchema = z.object({
  businessDate: z.string().refine(validDate),
  status: z.enum(['PRESENT', 'ABSENT', 'HALF_DAY', 'LEAVE', 'WEEKLY_OFF']),
  note: z.string().trim().max(200).default(''),
});
const monthSchema = z.string().regex(/^\d{4}-(0[1-9]|1[0-2])$/);
const termsSchema = z.object({ effectiveMonth: monthSchema, monthlyPaise: z.number().int().min(0).max(100_000_000) });
const moneySchema = z.object({
  salaryMonth: monthSchema,
  kind: z.enum(['ADVANCE', 'SALARY_PAYMENT', 'ADJUSTMENT_ADD', 'ADJUSTMENT_DEDUCT']),
  amountPaise: z.number().int().positive().max(100_000_000),
  note: z.string().trim().max(200).default(''),
  paymentMode: z.enum(['CASH', 'UPI', 'BANK']).optional(),
  payingShopId: z.string().trim().min(1).optional(),
});
const transferSchema = z.object({
  expectedVersion: z.number().int().nonnegative(),
  fromShopId: z.string().trim().min(1),
  toShopId: z.string().trim().min(1),
});
const reversalSchema = z.object({
  reason: z.string().trim().min(1).max(200),
  cashReturned: z.boolean().default(false),
  returnShopId: z.string().trim().min(1).optional(),
});
const correctionSchema = z.object({
  effectiveMonth: monthSchema,
  previousPaise: z.number().int().min(0).max(100_000_000),
  correctedPaise: z.number().int().min(0).max(100_000_000),
  reason: z.string().trim().min(1).max(200),
});
function validDate(value: string) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const date = new Date(value + 'T00:00:00Z');
  return !Number.isNaN(date.valueOf()) && date.toISOString().slice(0, 10) === value;
}

export function registerStaffRoutes(app: Hono<Bindings>) {
  app.get('/api/v1/employees', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const date = c.req.query('date');
    if (date !== undefined) {
      if (!validDate(date)) return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose a valid date.');
      const { results } = await c.env.DB.prepare(
        `SELECT e.id, e.shop_id AS shopId, e.name, e.role_title AS roleTitle, e.active, e.version,
           a.status AS attendanceStatus, a.note AS attendanceNote,
           EXISTS(SELECT 1 FROM employee_leave_requests l
             WHERE l.employee_id = e.id AND l.shop_id = e.shop_id AND l.status = 'APPROVED'
               AND ?1 BETWEEN l.start_date AND l.end_date) AS approvedLeave
         FROM employees e LEFT JOIN employee_attendance a
           ON a.employee_id = e.id AND a.shop_id = e.shop_id AND a.business_date = ?1
         WHERE (?2 IS NULL OR e.shop_id = ?2) ORDER BY e.active DESC, e.name`,
      ).bind(date, scope.shopId).all();
      return jsonSuccess(c, { date, employees: results });
    }
    const { results } = await c.env.DB.prepare(
      'SELECT id, shop_id AS shopId, name, role_title AS roleTitle, active, version FROM employees WHERE (? IS NULL OR shop_id = ?) ORDER BY active DESC, name',
    ).bind(scope.shopId, scope.shopId).all();
    return jsonSuccess(c, { employees: results });
  });

  app.post('/api/v1/employees', c => command(c, employeeSchema, async (input, write) => {
    const scope = resolveWriteShopScope(c.get('actor'), input.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const shop = await c.env.DB.prepare('SELECT id FROM shops WHERE id = ? AND is_active = 1').bind(scope.shopId).first();
    if (!shop) return jsonError(c, 404, 'NOT_FOUND', 'Branch not found.');
    const id = crypto.randomUUID();
    return finish(c, write, [
      c.env.DB.prepare('INSERT INTO employees (id, shop_id, name, role_title, created_at, created_by) VALUES (?, ?, ?, ?, ?, ?)')
        .bind(id, scope.shopId, input.name, input.roleTitle, write.at, c.get('actor').id),
      audit(c, write, scope.shopId, 'CREATE', 'employee', id),
    ], { id });
  }));

  app.post('/api/v1/employees/:id/edit', async c => {
    const id = c.req.param('id');
    const employee = await c.env.DB.prepare('SELECT shop_id AS shopId FROM employees WHERE id = ?').bind(id).first<{shopId: string}>();
    if (!employee) return jsonError(c, 404, 'NOT_FOUND', 'Employee not found.');
    const scope = resolveWriteShopScope(c.get('actor'), employee.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    return command(c, editSchema, async (input, write) => finish(c, write, [
      c.env.DB.prepare('UPDATE employees SET name = ?, role_title = ?, active = ?, version = ? WHERE id = ?')
        .bind(input.name, input.roleTitle, input.active ? 1 : 0, input.expectedVersion + 1, id),
      audit(c, write, scope.shopId, 'UPDATE', 'employee', id),
    ], { id, version: input.expectedVersion + 1 }));
  });

  app.post('/api/v1/employees/:id/transfer', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can transfer staff between branches.');
    const id = c.req.param('id');
    return command(c, transferSchema, async (input, write) => {
      const employee = await c.env.DB.prepare('SELECT shop_id AS shopId FROM employees WHERE id = ?').bind(id).first<{shopId: string}>();
      if (!employee) return jsonError(c, 404, 'NOT_FOUND', 'Employee not found.');
      if (employee.shopId !== input.fromShopId) return jsonError(c, 409, 'CONFLICT', 'The employee branch changed. Reload the record.');
      if (input.fromShopId === input.toShopId) return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose a different branch.');
      const target = await c.env.DB.prepare('SELECT id FROM shops WHERE id = ? AND is_active = 1').bind(input.toShopId).first();
      if (!target) return jsonError(c, 404, 'NOT_FOUND', 'Destination branch not found.');
      const transferId = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare('UPDATE employees SET shop_id = ?, version = ? WHERE id = ?')
          .bind(input.toShopId, input.expectedVersion + 1, id),
        c.env.DB.prepare('INSERT INTO employee_transfers (id, employee_id, from_shop_id, to_shop_id, transferred_at, transferred_by) VALUES (?, ?, ?, ?, ?, ?)')
          .bind(transferId, id, input.fromShopId, input.toShopId, write.at, c.get('actor').id),
        audit(c, write, input.fromShopId, 'TRANSFER', 'employee', id),
        audit(c, write, input.toShopId, 'TRANSFER_IN', 'employee', id),
      ], { id, shopId: input.toShopId, version: input.expectedVersion + 1 });
    });
  });

  app.get('/api/v1/employees/:id/transfers', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can view transfer history.');
    const { results } = await c.env.DB.prepare(`SELECT from_shop_id AS fromShopId, to_shop_id AS toShopId, transferred_at AS transferredAt
      FROM employee_transfers WHERE employee_id = ? ORDER BY rowid DESC`).bind(c.req.param('id')).all();
    return jsonSuccess(c, { transfers: results });
  });

  app.get('/api/v1/jobs/:id/tasks', async c => {
    const job = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_cards WHERE id = ?').bind(c.req.param('id')).first<{shopId: string}>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Job not found.');
    const scope = resolveReadShopScope(c.get('actor'), job.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const { results } = await c.env.DB.prepare(
      'SELECT t.id, t.employee_id AS employeeId, e.name AS employeeName, t.description, t.status, t.completed_at AS completedAt FROM employee_tasks t JOIN employees e ON e.id = t.employee_id WHERE t.job_id = ? ORDER BY t.created_at',
    ).bind(c.req.param('id')).all();
    return jsonSuccess(c, { tasks: results });
  });

  app.post('/api/v1/jobs/:id/tasks', async c => {
    const jobId = c.req.param('id');
    const job = await c.env.DB.prepare('SELECT shop_id AS shopId FROM job_cards WHERE id = ?').bind(jobId).first<{shopId: string}>();
    if (!job) return jsonError(c, 404, 'NOT_FOUND', 'Job not found.');
    const scope = resolveWriteShopScope(c.get('actor'), job.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    return command(c, taskSchema, async (input, write) => {
      const id = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare("INSERT INTO employee_tasks (id, shop_id, job_id, employee_id, description, status, created_at, created_by) VALUES (?, ?, ?, ?, ?, 'OPEN', ?, ?)")
          .bind(id, scope.shopId, jobId, input.employeeId, input.description, write.at, c.get('actor').id),
        audit(c, write, scope.shopId, 'ASSIGN', 'employee_task', id),
      ], { id });
    });
  });

  app.post('/api/v1/tasks/:id/complete', async c => {
    const id = c.req.param('id');
    const task = await c.env.DB.prepare('SELECT shop_id AS shopId FROM employee_tasks WHERE id = ?').bind(id).first<{shopId: string}>();
    if (!task) return jsonError(c, 404, 'NOT_FOUND', 'Task not found.');
    const scope = resolveWriteShopScope(c.get('actor'), task.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    return command(c, z.object({}), async (_input, write) => finish(c, write, [
      c.env.DB.prepare("UPDATE employee_tasks SET status = 'COMPLETED', completed_at = ?, completed_business_date = ?, completed_by = ? WHERE id = ?")
        .bind(write.at, write.date, c.get('actor').id, id),
      audit(c, write, scope.shopId, 'COMPLETE', 'employee_task', id),
    ], { id }));
  });

  app.get('/api/v1/staff/performance', async c => {
    const scope = resolveReadShopScope(c.get('actor'), c.req.query('shop_id'));
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const month = c.req.query('month') || getBusinessDate(new Date(), c.env.TIMEZONE || 'Asia/Kolkata').slice(0, 7);
    if (!monthSchema.safeParse(month).success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose a valid month.');
    const { results } = await c.env.DB.prepare(
      `SELECT e.id, e.name, e.role_title AS roleTitle,
       CASE WHEN ?2 IS NOT NULL AND e.shop_id != ?2 THEN ?2 ELSE e.shop_id END AS shopId,
       CASE WHEN ?2 IS NOT NULL AND e.shop_id != ?2 THEN 1 ELSE 0 END AS historicalOnly,
       COUNT(CASE WHEN t.status = 'OPEN' THEN 1 END) AS openTasks,
       COUNT(CASE WHEN t.status = 'COMPLETED' AND substr(t.completed_business_date, 1, 7) = ?1 THEN 1 END) AS completedTasks
       FROM employees e LEFT JOIN employee_tasks t ON t.employee_id = e.id AND (?2 IS NULL OR t.shop_id = ?2)
       WHERE (?2 IS NULL OR e.shop_id = ?2 OR t.shop_id = ?2) GROUP BY e.id ORDER BY e.name`,
    ).bind(month, scope.shopId).all();
    if (c.req.query('include_tasks') === '1') {
      const { results: tasks } = await c.env.DB.prepare(
        `SELECT t.id, t.employee_id AS employeeId, t.shop_id AS shopId, t.description, t.status,
           t.job_id AS jobId, j.job_number AS jobNumber,
           COALESCE(j.registration_display_snapshot, v.registration_display) AS registrationDisplay,
           t.completed_business_date AS completedDate
         FROM employee_tasks t JOIN job_cards j ON j.id = t.job_id AND j.shop_id = t.shop_id
         JOIN vehicles v ON v.id = j.vehicle_id
         WHERE (?2 IS NULL OR t.shop_id = ?2)
           AND (t.status = 'OPEN' OR substr(t.completed_business_date, 1, 7) = ?1)
         ORDER BY t.status DESC, t.completed_at DESC, t.created_at`,
      ).bind(month, scope.shopId).all();
      const { results: openJobs } = await c.env.DB.prepare(
        `SELECT j.id, j.shop_id AS shopId, j.job_number AS jobNumber, j.assigned_staff_name AS staffName,
           COALESCE(j.registration_display_snapshot, v.registration_display) AS registrationDisplay,
           j.complaint_summary AS description
         FROM job_cards j JOIN vehicles v ON v.id = j.vehicle_id
         WHERE (?1 IS NULL OR j.shop_id = ?1) AND j.stage != 'DELIVERED_AND_CLOSED'
         ORDER BY j.job_number DESC`,
      ).bind(scope.shopId).all();
      const { results: washes } = await c.env.DB.prepare(
        `SELECT id, shop_id AS shopId, wash_number AS washNumber, assigned_washer AS staffName,
           registration_display AS registrationDisplay, package_name AS description
         FROM wash_orders WHERE (?1 IS NULL OR shop_id = ?1)
           AND stage IN ('WAITING', 'WASHING_AND_DRYING', 'READY_FOR_PICKUP')`,
      ).bind(scope.shopId).all();
      return jsonSuccess(c, { month, employees: results, tasks, openJobs, washes });
    }
    return jsonSuccess(c, { month, employees: results });
  });

  app.post('/api/v1/employees/:id/attendance', async c => {
    const id = c.req.param('id');
    const employee = await c.env.DB.prepare('SELECT shop_id AS shopId FROM employees WHERE id = ?').bind(id).first<{shopId: string}>();
    if (!employee) return jsonError(c, 404, 'NOT_FOUND', 'Employee not found.');
    const scope = resolveWriteShopScope(c.get('actor'), employee.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    try { return await command(c, attendanceSchema, async (input, write) => finish(c, write, [
      c.env.DB.prepare(`INSERT INTO employee_attendance (id, employee_id, shop_id, business_date, status, note, recorded_at, recorded_by)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(employee_id, business_date) DO UPDATE SET
        status = excluded.status, note = excluded.note, recorded_at = excluded.recorded_at, recorded_by = excluded.recorded_by`)
        .bind(crypto.randomUUID(), id, scope.shopId, input.businessDate, input.status, input.note, write.at, c.get('actor').id),
      c.env.DB.prepare(`INSERT INTO employee_attendance_history (id, employee_id, shop_id, business_date, status, note, recorded_at, recorded_by)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?)`)
        .bind(crypto.randomUUID(), id, scope.shopId, input.businessDate, input.status, input.note, write.at, c.get('actor').id),
      audit(c, write, scope.shopId, 'RECORD', 'attendance', id),
    ], { employeeId: id, businessDate: input.businessDate })); }
    catch (error) {
      if (error instanceof Error && error.message.includes('ATTENDANCE_CORRECTION_REASON_REQUIRED'))
        return jsonError(c, 400, 'CORRECTION_REASON_REQUIRED', 'Add a note explaining why this attendance record is being corrected.');
      throw error;
    }
  });

  app.get('/api/v1/employees/:id/attendance', async c => {
    const id = c.req.param('id');
    const employee = await c.env.DB.prepare('SELECT shop_id AS shopId FROM employees WHERE id = ?').bind(id).first<{shopId: string}>();
    if (!employee) return jsonError(c, 404, 'NOT_FOUND', 'Employee not found.');
    const scope = resolveReadShopScope(c.get('actor'), employee.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const month = c.req.query('month') || getBusinessDate(new Date(), c.env.TIMEZONE || 'Asia/Kolkata').slice(0, 7);
    if (!monthSchema.safeParse(month).success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose a valid month.');
    const { results } = await c.env.DB.prepare('SELECT business_date AS businessDate, status, note FROM employee_attendance WHERE employee_id = ? AND substr(business_date, 1, 7) = ? AND (? IS NULL OR shop_id = ?) ORDER BY business_date DESC').bind(id, month, scope.shopId, scope.shopId).all();
    return jsonSuccess(c, { month, attendance: results });
  });

  app.get('/api/v1/employees/:id/attendance/history', async c => {
    const id = c.req.param('id');
    const employee = await c.env.DB.prepare('SELECT shop_id AS shopId FROM employees WHERE id = ?').bind(id).first<{shopId: string}>();
    if (!employee) return jsonError(c, 404, 'NOT_FOUND', 'Employee not found.');
    const scope = resolveReadShopScope(c.get('actor'), employee.shopId);
    if (!scope.ok) return jsonError(c, 403, 'BRANCH_FORBIDDEN', scope.message);
    const month = c.req.query('month') || getBusinessDate(new Date(), c.env.TIMEZONE || 'Asia/Kolkata').slice(0, 7);
    if (!monthSchema.safeParse(month).success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose a valid month.');
    const { results } = await c.env.DB.prepare(`SELECT h.business_date AS businessDate, h.status, h.note,
      h.recorded_at AS recordedAt, u.display_name AS recordedBy, h.shop_id AS shopId
      FROM employee_attendance_history h JOIN users_profiles u ON u.id = h.recorded_by
      WHERE h.employee_id = ? AND substr(h.business_date, 1, 7) = ? AND (? IS NULL OR h.shop_id = ?)
      ORDER BY h.recorded_at DESC, h.rowid DESC LIMIT 500`)
      .bind(id, month, scope.shopId, scope.shopId).all();
    return jsonSuccess(c, { month, history: results, limit: 500 });
  });

  app.post('/api/v1/employees/:id/pay-terms', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can manage salary.');
    const id = c.req.param('id');
    const employee = await c.env.DB.prepare('SELECT shop_id AS shopId FROM employees WHERE id = ?').bind(id).first<{shopId: string}>();
    if (!employee) return jsonError(c, 404, 'NOT_FOUND', 'Employee not found.');
    return command(c, termsSchema, async (input, write) => finish(c, write, [
      c.env.DB.prepare('INSERT INTO employee_pay_terms (id, employee_id, monthly_paise, effective_month, created_at, created_by) VALUES (?, ?, ?, ?, ?, ?)')
        .bind(crypto.randomUUID(), id, input.monthlyPaise, input.effectiveMonth, write.at, c.get('actor').id),
      audit(c, write, employee.shopId, 'SET_TERMS', 'employee', id),
    ], { employeeId: id }));
  });

  app.post('/api/v1/employees/:id/pay-terms/correct', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can manage salary.');
    const id = c.req.param('id');
    const employee = await c.env.DB.prepare('SELECT shop_id AS shopId FROM employees WHERE id = ?').bind(id).first<{shopId: string}>();
    if (!employee) return jsonError(c, 404, 'NOT_FOUND', 'Employee not found.');
    return command(c, correctionSchema, async (input, write) => {
      const term = await c.env.DB.prepare('SELECT id FROM employee_pay_terms WHERE employee_id = ? AND effective_month = ?')
        .bind(id, input.effectiveMonth).first<{id: string}>();
      if (!term) return jsonError(c, 404, 'NOT_FOUND', 'Salary terms for that month were not found.');
      return finish(c, write, [
        c.env.DB.prepare(`INSERT INTO employee_pay_term_corrections (id, pay_term_id, previous_paise, corrected_paise, reason, created_at, created_by)
          VALUES (?, ?, ?, ?, ?, ?, ?)`).bind(crypto.randomUUID(), term.id, input.previousPaise, input.correctedPaise, input.reason, write.at, c.get('actor').id),
        audit(c, write, employee.shopId, 'CORRECT_TERMS', 'employee', id),
      ], { employeeId: id, effectiveMonth: input.effectiveMonth });
    });
  });

  app.post('/api/v1/employees/:id/payments', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can record payroll.');
    const id = c.req.param('id');
    const employee = await c.env.DB.prepare('SELECT shop_id AS shopId FROM employees WHERE id = ?').bind(id).first<{shopId: string}>();
    if (!employee) return jsonError(c, 404, 'NOT_FOUND', 'Employee not found.');
    return command(c, moneySchema, async (input, write) => {
      const isPayout = input.kind === 'ADVANCE' || input.kind === 'SALARY_PAYMENT';
      if (isPayout && !input.paymentMode) return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose the payment method.');
      const payingShopId = input.payingShopId ?? employee.shopId;
      const shop = await c.env.DB.prepare('SELECT id FROM shops WHERE id = ? AND is_active = 1').bind(payingShopId).first();
      if (!shop) return jsonError(c, 404, 'NOT_FOUND', 'Paying branch not found.');
      const entryId = crypto.randomUUID();
      const statements = [
        c.env.DB.prepare(`INSERT INTO employee_money_entries (id, employee_id, shop_id, salary_month, business_date, kind, amount_paise, note, recorded_at, recorded_by, payment_mode)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`)
          .bind(entryId, id, payingShopId, input.salaryMonth, write.date, input.kind, input.amountPaise, input.note, write.at, c.get('actor').id, isPayout ? input.paymentMode : null),
        audit(c, write, payingShopId, 'RECORD', 'payroll_entry', entryId),
      ];
      if (isPayout && input.paymentMode === 'CASH') {
        statements.push(c.env.DB.prepare(`INSERT INTO employee_cash_movements
          (id, payroll_entry_id, shop_id, business_date, amount_paise, created_at, created_by)
          VALUES (?, ?, ?, ?, ?, ?, ?)`)
          .bind(crypto.randomUUID(), entryId, payingShopId, write.date, -input.amountPaise, write.at, c.get('actor').id));
      }
      return finish(c, write, statements, { id: entryId });
    });
  });

  app.post('/api/v1/employees/:id/payments/:entryId/reverse', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can correct payroll.');
    const id = c.req.param('id');
    const entryId = c.req.param('entryId');
    return command(c, reversalSchema, async (input, write) => {
      const entry = await c.env.DB.prepare(`SELECT id, employee_id AS employeeId, shop_id AS shopId, salary_month AS salaryMonth,
        kind, amount_paise AS amountPaise, payment_mode AS paymentMode, reversal_of AS reversalOf
        FROM employee_money_entries WHERE id = ? AND employee_id = ?`).bind(entryId, id)
        .first<{id: string; employeeId: string; shopId: string; salaryMonth: string; kind: string; amountPaise: number; paymentMode: string | null; reversalOf: string | null}>();
      if (!entry) return jsonError(c, 404, 'NOT_FOUND', 'Payroll entry not found.');
      if (entry.reversalOf) return jsonError(c, 400, 'VALIDATION_ERROR', 'Select the original payroll entry.');
      if (input.cashReturned && (entry.paymentMode !== 'CASH' || !input.returnShopId)) return jsonError(c, 400, 'VALIDATION_ERROR', 'Select a branch for a returned cash payment.');
      if (input.cashReturned) {
        const shop = await c.env.DB.prepare('SELECT id FROM shops WHERE id = ? AND is_active = 1').bind(input.returnShopId).first();
        if (!shop) return jsonError(c, 404, 'NOT_FOUND', 'Return branch not found.');
      }
      const reversalId = crypto.randomUUID();
      const statements = [
        c.env.DB.prepare(`INSERT INTO employee_money_entries (id, employee_id, shop_id, salary_month, business_date, kind,
          amount_paise, note, recorded_at, recorded_by, payment_mode, reversal_of) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`)
          .bind(reversalId, id, input.cashReturned ? input.returnShopId : entry.shopId, entry.salaryMonth, write.date, entry.kind,
            entry.amountPaise, input.reason, write.at, c.get('actor').id, entry.paymentMode, entry.id),
        audit(c, write, entry.shopId, 'REVERSE', 'payroll_entry', entry.id),
      ];
      if (input.cashReturned) statements.push(c.env.DB.prepare(`INSERT INTO employee_cash_movements
        (id, payroll_entry_id, shop_id, business_date, amount_paise, created_at, created_by) VALUES (?, ?, ?, ?, ?, ?, ?)`)
        .bind(crypto.randomUUID(), reversalId, input.returnShopId, write.date, entry.amountPaise, write.at, c.get('actor').id));
      return finish(c, write, statements, { id: reversalId, originalId: entry.id });
    });
  });

  app.get('/api/v1/employees/:id/payslips', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can view payslips.');
    const month = c.req.query('month');
    if (!month || !monthSchema.safeParse(month).success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose a valid month.');
    const { results } = await c.env.DB.prepare(`SELECT id, salary_month AS salaryMonth, revision, employee_name AS employeeName,
      role_title AS roleTitle, shop_id AS shopId, base_paise AS basePaise, advances_paise AS advancesPaise,
      salary_payments_paise AS salaryPaymentsPaise, additions_paise AS additionsPaise, deductions_paise AS deductionsPaise,
      remaining_paise AS remainingPaise, issued_at AS issuedAt FROM employee_payslips
      WHERE employee_id = ? AND salary_month = ? ORDER BY revision DESC`).bind(c.req.param('id'), month).all();
    return jsonSuccess(c, { payslips: results });
  });

  app.post('/api/v1/employees/:id/payslips', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can issue payslips.');
    const id = c.req.param('id');
    return command(c, z.object({ salaryMonth: monthSchema }), async (input, write) => {
      const employee = await c.env.DB.prepare('SELECT shop_id AS shopId FROM employees WHERE id = ?').bind(id).first<{shopId: string}>();
      if (!employee) return jsonError(c, 404, 'NOT_FOUND', 'Employee not found.');
      const terms = await c.env.DB.prepare('SELECT id FROM employee_pay_terms WHERE employee_id = ? AND effective_month <= ? LIMIT 1').bind(id, input.salaryMonth).first();
      if (!terms) return jsonError(c, 409, 'CONFLICT', 'Set monthly salary before issuing a payslip.');
      const slipId = crypto.randomUUID();
      return finish(c, write, [
        c.env.DB.prepare(`WITH base AS (
            SELECT COALESCE((SELECT corrected_paise FROM employee_pay_term_corrections WHERE pay_term_id = t.id ORDER BY rowid DESC LIMIT 1), t.monthly_paise) AS amount
            FROM employee_pay_terms t WHERE employee_id = ?1 AND effective_month <= ?2 ORDER BY effective_month DESC LIMIT 1
          ), totals AS (
            SELECT COALESCE(SUM(CASE WHEN kind = 'ADVANCE' THEN amount_paise * CASE WHEN reversal_of IS NULL THEN 1 ELSE -1 END ELSE 0 END), 0) AS advances,
              COALESCE(SUM(CASE WHEN kind = 'SALARY_PAYMENT' THEN amount_paise * CASE WHEN reversal_of IS NULL THEN 1 ELSE -1 END ELSE 0 END), 0) AS paid,
              COALESCE(SUM(CASE WHEN kind = 'ADJUSTMENT_ADD' THEN amount_paise * CASE WHEN reversal_of IS NULL THEN 1 ELSE -1 END ELSE 0 END), 0) AS additions,
              COALESCE(SUM(CASE WHEN kind = 'ADJUSTMENT_DEDUCT' THEN amount_paise * CASE WHEN reversal_of IS NULL THEN 1 ELSE -1 END ELSE 0 END), 0) AS deductions
            FROM employee_money_entries WHERE employee_id = ?1 AND salary_month = ?2
          )
          INSERT INTO employee_payslips (id, employee_id, shop_id, salary_month, revision, employee_name, role_title,
            base_paise, advances_paise, salary_payments_paise, additions_paise, deductions_paise, remaining_paise, issued_at, issued_by)
          SELECT ?3, e.id, e.shop_id, ?2, (SELECT COALESCE(MAX(revision),0)+1 FROM employee_payslips WHERE employee_id = ?1 AND salary_month = ?2),
            e.name, e.role_title, base.amount, totals.advances, totals.paid, totals.additions, totals.deductions,
            base.amount + totals.additions - totals.deductions - totals.advances - totals.paid, ?4, ?5
          FROM employees e CROSS JOIN base CROSS JOIN totals WHERE e.id = ?1`)
          .bind(id, input.salaryMonth, slipId, write.at, c.get('actor').id),
        audit(c, write, employee.shopId, 'ISSUE', 'payslip', slipId),
      ], { id: slipId });
    });
  });

  app.get('/api/v1/employees/:id/payroll', async c => {
    if (c.get('actor').role !== 'OWNER_ADMIN') return jsonError(c, 403, 'BRANCH_FORBIDDEN', 'Only the owner can view payroll.');
    const id = c.req.param('id');
    const employee = await c.env.DB.prepare('SELECT id FROM employees WHERE id = ?').bind(id).first();
    if (!employee) return jsonError(c, 404, 'NOT_FOUND', 'Employee not found.');
    const month = c.req.query('month') || getBusinessDate(new Date(), c.env.TIMEZONE || 'Asia/Kolkata').slice(0, 7);
    if (!monthSchema.safeParse(month).success) return jsonError(c, 400, 'VALIDATION_ERROR', 'Choose a valid month.');
    const [terms, ledger] = await c.env.DB.batch<Record<string, unknown>>([
      c.env.DB.prepare(`SELECT COALESCE((SELECT corrected_paise FROM employee_pay_term_corrections WHERE pay_term_id = t.id ORDER BY rowid DESC LIMIT 1), t.monthly_paise) AS monthlyPaise,
        t.effective_month AS effectiveMonth FROM employee_pay_terms t WHERE t.employee_id = ? AND t.effective_month <= ? ORDER BY t.effective_month DESC LIMIT 1`).bind(id, month),
      c.env.DB.prepare(`SELECT id, kind, amount_paise AS amountPaise, note, business_date AS businessDate, recorded_at AS recordedAt,
        payment_mode AS paymentMode, reversal_of AS reversalOf,
        EXISTS(SELECT 1 FROM employee_money_entries r WHERE r.reversal_of = m.id) AS isReversed
        FROM employee_money_entries m WHERE employee_id = ? AND salary_month = ? ORDER BY recorded_at DESC, rowid DESC`).bind(id, month),
    ]);
    const entries = ledger!.results;
    const totals = { advances: 0, salaryPayments: 0, adjustmentsAdd: 0, adjustmentsDeduct: 0 };
    for (const entry of entries) {
      const amount = Number(entry.amountPaise) * (entry.reversalOf ? -1 : 1);
      if (entry.kind === 'ADVANCE') totals.advances += amount;
      if (entry.kind === 'SALARY_PAYMENT') totals.salaryPayments += amount;
      if (entry.kind === 'ADJUSTMENT_ADD') totals.adjustmentsAdd += amount;
      if (entry.kind === 'ADJUSTMENT_DEDUCT') totals.adjustmentsDeduct += amount;
    }
    const base = terms!.results[0]?.monthlyPaise as number | undefined;
    return jsonSuccess(c, { month, monthlyPaise: base ?? null, effectiveMonth: terms!.results[0]?.effectiveMonth ?? null, ...totals,
      remainingPaise: base == null ? null : base + totals.adjustmentsAdd - totals.adjustmentsDeduct - totals.advances - totals.salaryPayments,
      entries });
  });
}
