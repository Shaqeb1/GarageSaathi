import type { Context } from 'hono';
import type { ContentfulStatusCode } from 'hono/utils/http-status';
import { getBusinessDate } from './date.js';
import type { ApiErrorCode, AppVariables, Env } from '../types.js';

type AppContext = Context<{ Bindings: Env; Variables: AppVariables }>;

export function jsonSuccess<T>(
  c: AppContext,
  data: T,
  status: ContentfulStatusCode = 200,
) {
  const requestId = c.get('requestId');
  const timeZone = c.env.TIMEZONE || 'Asia/Kolkata';
  return c.json(
    {
      data,
      meta: {
        requestId,
        environment: c.env.ENVIRONMENT || 'local',
        businessDate: getBusinessDate(new Date(), timeZone),
      },
    },
    status,
  );
}

export function jsonError(
  c: AppContext,
  status: ContentfulStatusCode,
  code: ApiErrorCode,
  message: string,
  details?: Record<string, unknown>,
) {
  const requestId = c.get('requestId');
  return c.json(
    {
      error: {
        code,
        message,
        requestId,
        ...(details ? { details } : {}),
      },
    },
    status,
  );
}
