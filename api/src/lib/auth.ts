import type { MiddlewareHandler } from 'hono';
import { createRemoteJWKSet, jwtVerify } from 'jose';
import { jsonError } from './response.js';
import type { AppVariables, Env, UserProfile } from '../types.js';

const FIREBASE_JWKS_URL =
  'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com';

const firebaseJwks = createRemoteJWKSet(new URL(FIREBASE_JWKS_URL));

export type TokenVerifier = (token: string, projectId: string) => Promise<{ uid: string }>;

export async function verifyFirebaseIdTokenWithKeySet(
  token: string,
  projectId: string,
  keySet: Parameters<typeof jwtVerify>[1],
): Promise<{ uid: string }> {
  const { payload } = await jwtVerify(token, keySet, {
    issuer: `https://securetoken.google.com/${projectId}`,
    audience: projectId,
  });
  if (typeof payload.sub !== 'string' || payload.sub.length === 0) {
    throw new Error('Firebase token missing subject');
  }
  return { uid: payload.sub };
}

export const verifyFirebaseIdToken: TokenVerifier = async (token, projectId) => {
  return verifyFirebaseIdTokenWithKeySet(token, projectId, firebaseJwks);
};

export function createAuthMiddleware(
  tokenVerifier: TokenVerifier = verifyFirebaseIdToken,
): MiddlewareHandler<{ Bindings: Env; Variables: AppVariables }> {
  return async (c, next) => {
    const envName = (c.env.ENVIRONMENT || 'local').toLowerCase();
    const authMode = (c.env.AUTH_MODE || 'firebase').toLowerCase();

    if (authMode === 'dev' && envName !== 'local' && envName !== 'test') {
      return jsonError(
        c,
        500,
        'CONFIG_ERROR',
        'Dev authentication is disallowed outside local/test environments.',
      );
    }

    const authHeader = c.req.header('authorization') || '';
    const bearerToken = authHeader.startsWith('Bearer ')
      ? authHeader.slice('Bearer '.length).trim()
      : '';

    let user: UserProfile | null = null;

    if (authMode === 'dev') {
      const devUserIdHeader = c.req.header('x-dev-user-id')?.trim();
      const devTokenUserId = bearerToken.startsWith('dev:')
        ? bearerToken.slice('dev:'.length).trim()
        : '';
      const lookupId = devTokenUserId || devUserIdHeader;

      if (!lookupId) {
        return jsonError(
          c,
          401,
          'UNAUTHORIZED',
          'Missing dev credentials. Supply x-dev-user-id or Bearer dev:<user_id>.',
        );
      }

      user = await c.env.DB.prepare(
        'SELECT id, firebase_uid, display_name, role, assigned_shop_id, is_active FROM users_profiles WHERE id = ?',
      )
        .bind(lookupId)
        .first<UserProfile>();
    } else {
      if (!bearerToken) {
        return jsonError(c, 401, 'UNAUTHORIZED', 'Missing Bearer Firebase ID token.');
      }
      if (!c.env.FIREBASE_PROJECT_ID) {
        return jsonError(c, 500, 'CONFIG_ERROR', 'FIREBASE_PROJECT_ID is not configured.');
      }

      let uid: string;
      try {
        const verified = await tokenVerifier(bearerToken, c.env.FIREBASE_PROJECT_ID);
        uid = verified.uid;
      } catch {
        return jsonError(c, 401, 'UNAUTHORIZED', 'Invalid or expired authentication token.');
      }

      user = await c.env.DB.prepare(
        'SELECT id, firebase_uid, display_name, role, assigned_shop_id, is_active FROM users_profiles WHERE firebase_uid = ?',
      )
        .bind(uid)
        .first<UserProfile>();
    }

    if (!user) {
      return jsonError(c, 401, 'UNAUTHORIZED', 'No active user profile mapped to this identity.');
    }

    if (user.is_active !== 1) {
      return jsonError(c, 403, 'ACCOUNT_DISABLED', 'This user account is disabled.');
    }

    c.set('actor', user);
    await next();
  };
}

export type ShopScopeResult =
  | { ok: true; mode: 'all'; shopId: null }
  | { ok: true; mode: 'single'; shopId: string }
  | { ok: false; message: string };

export function resolveReadShopScope(
  actor: UserProfile,
  requestedShopId?: string | null,
): ShopScopeResult {
  const requested = requestedShopId?.trim();
  if (actor.role === 'OWNER_ADMIN') {
    if (!requested || requested === 'all') {
      return { ok: true, mode: 'all', shopId: null };
    }
    return { ok: true, mode: 'single', shopId: requested };
  }

  if (!actor.assigned_shop_id) {
    return { ok: false, message: 'Manager account is missing an assigned branch.' };
  }

  if (requested && requested !== actor.assigned_shop_id) {
    return { ok: false, message: 'Access denied for the requested branch.' };
  }

  return { ok: true, mode: 'single', shopId: actor.assigned_shop_id };
}

export function resolveWriteShopScope(
  actor: UserProfile,
  requestedShopId?: string | null,
): { ok: true; shopId: string } | { ok: false; message: string } {
  const requested = requestedShopId?.trim();
  if (actor.role === 'OWNER_ADMIN') {
    if (!requested || requested === 'all') {
      return { ok: false, message: 'A specific shop_id is required for write operations.' };
    }
    return { ok: true, shopId: requested };
  }

  if (!actor.assigned_shop_id) {
    return { ok: false, message: 'Manager account is missing an assigned branch.' };
  }

  if (requested && requested !== actor.assigned_shop_id) {
    return { ok: false, message: 'Cannot write records for another branch.' };
  }

  return { ok: true, shopId: actor.assigned_shop_id };
}
