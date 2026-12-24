export type UserRole = 'OWNER_ADMIN' | 'SHOP_MANAGER';

export interface UserProfile {
  id: string;
  firebase_uid: string | null;
  display_name: string;
  role: UserRole;
  assigned_shop_id: string | null;
  is_active: number;
}

export interface Env {
  DB: D1Database;
  ENVIRONMENT: string;
  AUTH_MODE: string;
  TIMEZONE: string;
  FIREBASE_PROJECT_ID: string;
  FEATURE_FLAGS?: string;
}

export interface AppVariables {
  requestId: string;
  actor: UserProfile;
}

export type ApiErrorCode =
  | 'UNAUTHORIZED'
  | 'ACCOUNT_DISABLED'
  | 'BRANCH_FORBIDDEN'
  | 'VALIDATION_ERROR'
  | 'MISSING_IDEMPOTENCY_KEY'
  | 'IDEMPOTENCY_CONFLICT'
  | 'NOT_FOUND'
  | 'CONFLICT'
  | 'SHIFT_OVERLAP'
  | 'ROSTER_DEPARTED'
  | 'CORRECTION_REASON_REQUIRED'
  | 'CONFIG_ERROR'
  | 'INTERNAL_ERROR';
