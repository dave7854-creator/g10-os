# G10 OS development rules

G10 OS is exclusively for automotive operations. DropSource HQ is independent; do not modify it or introduce shared runtime dependencies or databases.

- Audit existing functionality before changing it. Preserve working integrations and workflows.
- Use feature branches and reviewed pull requests; do not deploy or merge untested changes.
- Run npm run typecheck, npm run lint and npm run build before release; report failures and do not hide them.
- Never commit credentials, customer records or production exports. Use environment configuration.
- Enforce authorization server-side; browser state is not an authorization boundary.
- Test database migrations in staging, verify backups and rollback plans before production changes.
- AI providers must be optional, budget-limited, bounded in retries, and subject to human approval for consequential actions.
- Keep changes scoped, document assumptions, and distinguish verified results from proposals.
