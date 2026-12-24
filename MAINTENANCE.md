# Maintaining GarageSaathi

## Triage

Reproduce with a minimal fixture. Record the affected revision and whether the issue risks data loss, breaks an existing workflow or requests a new capability. Route sensitive disclosures through [SECURITY.md](SECURITY.md).

## Review focus

Retry a partial payment and verify that neither the balance nor the parts count changes twice.

## Release checklist

- From `api` run `npm run typecheck` and `npm test`. For UI changes run `flutter test` from `app`.
- Check the first-run guide from a fresh clone with no local secrets.
- Review new dependencies, licenses and user-facing changes.
- Inspect the full diff and run a secret scan over the release history.
- Document compatibility, any migration, known gaps and rollback steps in the release notes.
- Link the issues and pull requests that actually shipped.
