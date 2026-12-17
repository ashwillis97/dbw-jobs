# DBW Jobs

Job management for DBW Contracting Ltd: quotes, jobs with live job costing, engineer scheduling, timesheets and invoicing.

- **App:** https://jobs.aw-communications.co.uk (GitHub Pages, test site)
- **Data & logins:** Supabase project `dbw-jobs` (London, eu-west-2)

## Access
- **Office** logins see everything.
- **Engineer** logins see only jobs they are assigned to, their own visits (not other engineers') and their own timesheets. No prices, margins or invoices. This is enforced by row-level security in the database, not just hidden in the app.
- Office users add, reset and remove logins in **Settings → Logins** (via the `manage-user` edge function).

## Files
- `index.html` – the whole app (no build step)
- `supabase/migrations/` – database schema, security rules and functions
- `supabase/functions/manage-user/` – office-only login management

The publishable key in `index.html` is meant to be public; all protection comes from the database rules. Never put a secret key in this repo.
