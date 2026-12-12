# SalonFlow

SalonFlow is a salon management system for tracking employees, attendance, services, commissions, payments, and business performance. It is designed to give salon managers a clear view of daily operations and reliable financial reporting.

> **Project status:** Initial repository setup. The repository currently contains the product README; application source, package configuration, database migrations, and automated workflows still need to be added.

## Product goals

SalonFlow should help a salon manager:

- Manage employees and their active/inactive status.
- Create and manage salon services and optional reference prices.
- Record daily employee attendance.
- Record services performed, the employee responsible, the actual amount charged, and the applicable commission.
- Track payments received against each service and any outstanding balance.
- See salon revenue share and employee earnings separately.
- Review weekly, quarterly, and annual performance reports.
- Identify employees with the highest attendance and earnings, as well as service productivity.

The initial release targets a single salon, while the data model should support multiple salons (tenants) without requiring a redesign.

## Core business rules

### Service pricing

- A catalogue price is optional and is a reference for the manager, not a restriction.
- The manager can record an actual charge that is lower or higher than the catalogue price.
- A service can be recorded even when no standard price has been configured.
- Commission is calculated from the **actual amount charged**, not the catalogue price.

### Commissions and earnings

- Managers can configure commission percentages for employees and services.
- If employee-specific commission overrides are supported, the applied rate must be visible on the service record.
- Every service transaction must preserve the commission rate and calculated amount that applied when it was recorded. Later settings changes must not rewrite historical earnings.
- Manager-authorized overrides should be auditable and include a reason.
- Employee commission and salon share must be reported separately.

### Payments and balances

- A service's amount charged is distinct from the amount collected.
- A service may have multiple payments.
- Outstanding balance is the amount charged less payments allocated to that service.
- Reports should distinguish sales/charges from cash actually collected.
- Salon share is not the same as net profit; expenses must be accounted for before profit can be calculated.

### Attendance

Attendance should support at least these statuses:

- Present
- Absent
- Late
- Half-day
- Approved leave
- Off-day

Attendance percentage should use scheduled working days as its denominator and exclude approved leave and off-days.

## Technology

The intended application stack is:

- **Web application:** Next.js (App Router), React, TypeScript
- **UI:** Tailwind CSS, shadcn/ui, Lucide React
- **Backend platform:** Supabase (PostgreSQL, Auth, and Storage)
- **Validation and forms:** Zod, React Hook Form
- **Data tables and charts:** TanStack Table, Recharts
- **Testing:** Vitest and Playwright
- **Deployment:** Vercel
- **Default locale settings:** KES currency and Africa/Nairobi timezone

Exact dependency versions, Node.js version, package manager, lockfile, and npm scripts are not yet defined in this repository. Update this section after the application scaffold and package configuration are committed. Do not assume commands or versions until they are confirmed by the repository configuration.

## Planned application areas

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

## Data and security principles

- Use PostgreSQL `NUMERIC`/decimal types for monetary values; do not use floating-point arithmetic for financial calculations.
- Scope tenant-owned records by `salon_id`.
- Enforce authorization on the server and with Supabase Row Level Security (RLS).
- Never expose the Supabase service-role key in browser code.
- Validate all user input on the server, even when client-side validation is also present.
- Preserve financial history. Do not silently delete or rewrite completed service and payment records; use reversals or audited corrections.
- Record important changes to financial data and permissions in an audit log.
- Store timestamps consistently and present dates/times using the salon's configured timezone.

## Local development

### Prerequisites

Before local setup instructions can be finalized, the repository needs its application scaffold and package configuration. The following are required by the intended stack:

- Node.js (the supported version will be pinned in the project configuration)
- The package manager indicated by the committed lockfile
- A Supabase project for local or shared development
- Git

### Setup status

The repository does not yet contain a `package.json`, lockfile, `.env.example`, or README-backed setup scripts. Therefore, install, development, build, lint, and test commands are intentionally not listed as executable commands yet.

Once the scaffold is committed, document the exact commands here and keep them aligned with `package.json`, the lockfile, and CI.

### Environment variables

Create a local `.env.local` only after the application scaffold defines the required environment variable names. Commit an `.env.example` containing variable names and safe placeholder values, never real credentials.

Expected Supabase configuration will normally include a project URL and a publishable/anonymous client key. A service-role secret, if required for trusted server-side operations, must remain server-only and must never use a `NEXT_PUBLIC_` prefix. Confirm the exact names against the implemented application before adding them here.

## Testing and quality

The planned quality checks are:

- **Vitest:** unit and integration tests for business rules, commission calculations, payment allocation, reporting calculations, and validation.
- **Playwright:** end-to-end tests for manager workflows, attendance, service recording, payments, and reports.
- **Build checks:** production build and type checking in CI.

Financial calculations should have tests covering partial payments, changed commission settings, overrides, zero or missing catalogue prices, and rounding.

## Reporting definitions

Reports should make the following measures explicit:

| Measure | Meaning |
| --- | --- |
| Amount charged | Total value of services recorded |
| Amount collected | Payments received and allocated |
| Outstanding balance | Amount charged less allocated payments |
| Employee commission | Earnings due to employees under the recorded commission rules |
| Salon share | Amount remaining for the salon after employee commission |
| Net profit | Not calculated unless operating expenses are also recorded |

Weekly, quarterly, and annual reports should use consistent date boundaries and clearly state the period being reported.

## Contribution and project conventions

- Keep business calculations in reusable, testable modules rather than embedding them in UI components.
- Use server-side authorization for every protected operation.
- Add or update tests when changing financial or attendance logic.
- Update this README whenever setup commands, environment variables, or supported runtime versions change.
- Never commit `.env.local`, access tokens, service-role keys, or other secrets.

## Roadmap

- [ ] Commit the Next.js application scaffold and dependency manifest.
- [ ] Pin the Node.js version and commit the package-manager lockfile.
- [ ] Add `.env.example` with the verified variable names.
- [ ] Configure Supabase schema, migrations, Auth, and RLS policies.
- [ ] Implement employee, service, and commission management.
- [ ] Implement attendance and service recording.
- [ ] Implement payment allocation and financial summaries.
- [ ] Implement reports and analytics.
- [ ] Add Vitest and Playwright coverage.
- [ ] Add CI checks and Vercel deployment configuration.

---

SalonFlow — salon operations and performance management.
