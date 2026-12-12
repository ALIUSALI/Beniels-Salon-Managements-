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

4. Add your Supabase project URL and publishable key to `.env.local`.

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
- `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY`

Never expose a Supabase service-role or secret key to the browser. If privileged server-side operations are introduced later, keep their credentials server-only and document them separately.

## Product scope

The application is planned around these areas:

1. Dashboard
2. Employees
3. Attendance
4. Services catalogue
5. Commission settings
6. Record service
7. Payments and collections
8. Service history
9. Reports and analytics
10. Settings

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

This commit establishes the Next.js application foundation, a starter dashboard, Supabase SSR client helpers, a unit test example, a Playwright smoke test, and a GitHub Actions quality workflow. The actual salon workflows, database schema, migrations, authentication screens, and authorization policies are not implemented yet.

A generated npm lockfile still needs to be committed. The environment used to prepare this scaffold could not reach the npm registry, so a valid dependency-resolved `package-lock.json` could not be generated here. Run `npm install` from the project root and commit the resulting lockfile before treating dependency installation and CI as reproducible.

## Roadmap

- [ ] Commit and verify `package-lock.json`.
- [ ] Configure Supabase schema, migrations, Auth, and RLS.
- [ ] Implement employee, service, and commission management.
- [ ] Implement attendance and service recording.
- [ ] Implement payment allocation and financial summaries.
- [ ] Implement reports and analytics.
- [ ] Expand unit and end-to-end test coverage.
- [ ] Configure Vercel deployment and production environment variables.

---
SalonFlow — salon operations and performance management.
