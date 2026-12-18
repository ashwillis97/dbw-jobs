# DBW Jobs, powered by OneYard

OneYard is the working name for the platform (17 Dec 2026). Each client keeps their own branding; OneYard appears as a small "Powered by OneYard" credit in the app, on the sign-in page and on job sheet / PO footers.

Job management for DBW Contracting Ltd: quotes, jobs with live job costing, engineer scheduling, timesheets and invoicing.

- **App:** https://dbw.oneyard.co.uk (GitHub Pages, test site)
- **Data & logins:** Supabase project `dbw-jobs` (London, eu-west-2)

## Access
- **Office** logins see everything.
- **Engineer** logins see only jobs they are assigned to, their own visits (not other engineers') and their own timesheets. No prices, margins or invoices. This is enforced by row-level security in the database, not just hidden in the app.
- Office users add, reset and remove logins in **Settings → Logins** (via the `manage-user` edge function).

## Sign-off and job sheets
- Engineers add notes and photos to each of their visits (photos are resized on the phone, stored in the private `job-photos` bucket).
- **Complete & sign off** shows every visit, note and photo on the job, then takes the customer's and engineer's signatures and marks the job complete.
- The job sheet is generated from that. Office: *Save as PDF / Print*, email the customer, then *Mark as sent*. The dashboard lists job sheets not yet sent.

## Attachments
- Office can attach site photos, surveys and drawings (photos, PDF, Word, Excel, CSV, up to 25 MB) to quotes, in the quote form or on the saved quote. Stored in the private `attachments` bucket.
- Accepting a quote carries its attachments over to the job. Engineers on the job see them under *Survey & documents*; office can add more on the job's *Files* tab.

## Purchase orders
- Office only. Create POs (supplier, items, required-by date, delivery address) from the POs page, a job or a quote. Numbered PO-0001, PO-0002, …
- POs linked to a job count as job costs (except Cancelled), reducing profit and margin. POs raised on a quote move to the job when the quote is accepted.
- Branded PO document to save as PDF and email to the supplier; receipts and supplier invoices can be attached (never visible to engineers).

## Engineers on site

- **Directions:** each visit and job has a Directions button (Apple Maps on iPhone, Google Maps elsewhere). It uses the job's Site if it contains a postcode, otherwise the customer's address.
- **Clock in / out:** engineers clock in from Today or the job page; a gold bar shows while they're on site. Clocking out asks for start/finish (editable), break minutes and work done, and fills in the hours (rounded to 15 minutes). Manual Log time still works.
- **Weak signal:** notes, photos, completion notes, status changes, time, clock in/out and sign-offs are saved on the phone when there's no signal and upload automatically when it returns (IndexedDB outbox). The app itself and the engineer's jobs open offline from a saved copy (sw.js + local snapshot).

## Bills received

Invoices has two tabs: Sales invoices (sent to customers) and Bills received (from subcontractors and suppliers). A bill records who it's from, their invoice number, type, job, optional PO, dates, amount + VAT, Unpaid/Paid, notes and a copy of their invoice. Bills count as job costs; a bill against a PO replaces that PO's estimate so nothing is counted twice. Office only.

## Numbering
- Jobs: `DBW-0001`, POs: `DBW/PO-0001` (prefixes in Settings → Company & defaults, stored in `settings.job_prefix` / `po_prefix`). Quotes `Q-0001`, invoices `INV-0001`.

## History timeline
- Every job and quote has a History log (office only), recorded by database triggers so engineer phone actions and office changes are always captured: status changes, engineers assigned, visits booked/changed/removed, visit notes, photos, time logged, costs, POs, invoices, files, signatures and job sheet sent.
- Every field change is logged (old → new value; long text just says "updated"), plus deletes, and browser-only actions (job sheet / PO printed or saved as PDF, email opened) via the `log_event` function.
- Each entry shows who, when, and whether it came from an engineer's phone, the office, or the system. A job's history includes its original quote.

## Files
- `index.html` – the whole app (no build step)
- `supabase/migrations/` – database schema, security rules and functions
- `supabase/functions/manage-user/` – office-only login management

The publishable key in `index.html` is meant to be public; all protection comes from the database rules. Never put a secret key in this repo.
