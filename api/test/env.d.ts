/// <reference path="../node_modules/@cloudflare/vitest-plugin/types/cloudflare-test.d.ts" />

declare namespace Cloudflare {
  interface Env {
    DB: D1Database;
    ENVIRONMENT: string;
    AUTH_MODE: string;
    TIMEZONE: string;
    FIREBASE_PROJECT_ID: string;
    FEATURE_FLAGS?: string;
    TEST_MIGRATIONS: import('cloudflare:test').D1Migration[];
  }
}

declare module '*?raw' {
  const content: string;
  export default content;
}
