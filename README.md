# SalonFlow

SalonFlow is a salon management system for tracking employees, attendance, services, commissions, payments, and business performance.

## Technology

- Next.js 15 (App Router), React 19, TypeScript
- Tailwind CSS 4 and Lucide React
- Supabase PostgreSQL, Auth, and Storage
- Vitest for unit tests
- Playwright for browser end-to-end tests
- GitHub Actions for CI; Vercel is the intended deployment platform

## Requirements

- Node.js **22.12.0** (pinned in `.nvmrc` and `.node-version`)
- npm 10 or later
- A Supabase project for backend features

## Getting started

1. Install and select Node.js 22.12.0:

   ```bash
   nvm install
   nvm use
   node --version
   ```

2. Install dependencies:

   ```bash
   npm install
   ```

3. Create your local environment file:

   ```bash
   cp .env.example .env.local
   ```

4. Add your Supabase project URL and publishable key to `.env.local`. The app also accepts the legacy `NEXT_PUBLIC_SUPABASE_ANON_KEY` name if that is how your project is configured.

5. Start the development server:

   ```bash
   npm run dev
   ```

   Open [http://localhost:3000](http://localhost:3000).

## Available scripts

| Command | Purpose |
| --- | --- |
| `npm run dev` | Start the local development server |
| `npm run build` | Create a production build |
| `npm run start` | Run the production server |
| `npm run lint` | Run ESLint |
| `npm run typecheck` | Run TypeScript checks |
| `npm test` | Run Vitest unit tests |
| `npm run test:watch` | Run Vitest in watch mode |
| `npm run test:e2e` | Run Playwright browser tests |

Install the Playwright browser once before running end-to-end tests:

```bash
npx playwright install chromium
```

## Environment variables

The committed `.env.example` documents the required client-side configuration names:

- `NEXT_PUBLIC_SUPABASE_URL`
- `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` (preferred), or `NEXT_PUBLIC_SUPABASE_ANON_KEY`

Never expose a Supabase service-role or secret key to the browser. The current database operations use authenticated, role-checked RPCs and do not require a service-role key.

## Database migrations

The migration files are forward-only because it is not known whether the original migration has been deployed elsewhere. Do not edit or delete the original migration history.

Apply and verify the migrations in timestamp order:

1. `supabase/migrations/20261213000000_initial_salonflow.sql`
2. `supabase/migrations/20261214000000_schema_integrity.sql`
3. `supabase/migrations/20261214001000_access_onboarding.sql`
4. `supabase/migrations/20261214002000_financial_operations.sql`
5. `supabase/migrations/20261214003000_owner_and_audit_hardening.sql`

Migrations are **never applied automatically by the application**. Before applying to any existing project, inspect its migration history and take a backup. Verify the complete sequence against a disposable local Supabase database first; `supabase db reset` resets the local database and deletes its local data. Do not run that command against a linked or production database. The schema migration intentionally stops if legacy payment totals or overlapping commission settings need manual reconciliation.

After local validation, apply only to an explicitly selected development project and verify its state before considering production. Do not apply or push migrations to production as part of routine application startup or deployment.

For a fresh local Supabase stack, start the services, reset only the local database to apply the complete migration sequence, and run the database tests:

```bash
supabase start
supabase db reset
supabase test db
```

The reset is destructive to the local database only. Never link the CLI to a hosted project for these commands. The SQL files under `supabase/preflight/` are read-only checks for upgrading an existing database: execute the schema-integrity preflight after the initial migration and before `20261214000000_schema_integrity.sql`; execute the financial-operations preflight after the schema-integrity and access/onboarding migrations and before `20261214002000_financial_operations.sql`. Run each against a disposable local copy at that exact migration state. Every violation count should be zero; the opening-receipt count is informational because the schema migration reconciles it.

## Authentication and salon onboarding

Users create an Auth account and confirm their email. A verified, unassigned user can register a salon; the database operation creates the salon and assigns that account as owner atomically. Owners/admins can assign verified Auth users to employee records and manage roles from Settings. Create/invite the Auth user first; never grant a role by editing user metadata or profile rows directly.

## Database role permissions

| Role | Tenant visibility | Allowed management |
| --- | --- | --- |
| Owner | All salon employees, customers, attendance, transactions, payments, commissions, and audit history | Manage salon members and roles, commission settings, and refunds |
| Admin | Same tenant-wide operational, customer, and financial visibility as the owner, including audit history | Assign employees/managers, manage operational records, commission settings, and refunds; cannot assign an owner or another admin |
| Manager | Tenant-wide employee, customer, attendance, transaction, payment, and commission visibility | Manage customer and attendance records and record transactions/receipts; cannot administer members, change roles or commissions, issue refunds, or read audit history |
| Employee | Their own employee record, attendance, and transactions/payments linked to their employee identity; salon service catalogue | Record their own services and receipts; cannot read customer records, another employee’s private records, or tenant-wide financial/audit history |

Managers intentionally have tenant-wide customer and financial visibility for day-to-day operations and reporting. Row Level Security still restricts every role to its assigned salon. Role and salon assignments are controlled by database RPCs; clients cannot update profile authorization fields directly.

## Financial operations

Service transactions and their initial receipts are recorded atomically. Later receipts and refunds use idempotent database operations; application clients do not insert or edit payment ledger rows directly. Refunds require an owner/admin, a reason, and an eligible original receipt. Refund history is retained, and commission reversals are separate audit records calculated proportionally to cumulative refunds, rounded to cents, and capped at the original commission snapshot.

Outstanding balances are based on the original service charge, cumulative refunds, and net receipts. Commission and salon-share snapshots on the original transaction are not silently rewritten.

Run application checks with `npm test`, `npm run typecheck`, and `npm run lint`. The pgTAP suite at `supabase/tests/security_and_financial_invariants.sql` exercises onboarding, all four roles, tenant isolation, transaction/receipt idempotency, refunds, proportional commission reversals, and last-owner protection. Run it with `supabase test db` against the local Supabase stack after applying the migrations. Database tests and migrations must be validated locally before application to a shared database; the pgTAP suite does not replace separate multi-session concurrency testing.

## Product scope

The application is planned around these areas:

1. Dashboard
2. Employees and attendance
3. Services catalogue and commission settings
4. Service transactions and collections
5. Refunds and commission reversal history
6. Reports and analytics
7. Role and salon settings

### Financial rules

- The catalogue price is optional and is not a restriction on the actual amount charged.
- Employee commission is calculated from the actual amount charged.
- Historical transactions preserve the commission rate and amount applied at the time of recording.
- Amount charged, amount collected, and outstanding balance are separate measures.
- Multiple payments can be allocated to one service.
- Salon share is not net profit unless expenses are also tracked.
- Use PostgreSQL `NUMERIC` for money; avoid floating-point financial calculations.

### Attendance rules

Attendance statuses include present, absent, late, half-day, approved leave, and off-day. Attendance percentage uses scheduled working days and excludes approved leave and off-days.

## Security principles

- Scope tenant-owned data by `salon_id`.
- Enforce authorization on the server and with Supabase Row Level Security.
- Validate inputs on the server.
- Do not rely on user-editable metadata for authorization decisions.
- Preserve financial history with audited corrections and reversals rather than silent edits or deletes.

## Current implementation status
The application includes protected Supabase routes, Auth signup/sign-in and salon onboarding, role-scoped operational screens, and atomic database-backed transaction, payment, refund, and commission operations. Live workflows require the environment variables and the reviewed migration sequence to be applied to a Supabase project.

## Remaining release checks

- [ ] Run the migration sequence and SQL invariant checks against a disposable local Supabase database.
- [ ] Inspect migration history and approve application to a development project.
- [ ] Expand end-to-end coverage and configure deployment after database validation.

---
SalonFlow — salon operations and performance management.
