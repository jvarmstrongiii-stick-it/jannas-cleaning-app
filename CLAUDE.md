# CRITICAL — Read Before Writing Any Code

1. **ALWAYS push to `main`.** Never leave work only on a feature branch.
2. **ALWAYS bump `APP_REV`** in jannas.html on every commit.
3. Set git identity before first commit:
   `git config user.email "..." && git config user.name "Claude"`
4. Deploy takes ~1 minute after push to main (Vercel project
   `insight17/jannas-cleaning-app`, connected via the Vercel dashboard).
   Live URL: https://jannas-cleaning-app.vercel.app — the long
   `jannas-cleaning-<hash>-insight17.vercel.app` URLs are frozen per-deploy
   snapshots, never share those. `vercel.json` rewrites `/` → `/jannas.html`
   (the file is NOT renamed to index.html) — that rewrite is what prevents
   the root-URL 404. `.vercelignore` keeps docs/SQL off the public site.
   `vercel.json` also sends `Cache-Control: no-cache, must-revalidate` so
   browsers revalidate on every load (r33 — before that, users kept seeing
   an old APP_REV after deploys until a hard refresh).
   GitHub Pages / the `gh-pages` branch is retired as of r18; don't re-add
   a Pages workflow.
   Gotcha (hit at r18): Vercel's Production Branch is copied from the
   GitHub repo's *default branch* at import time. This repo's default was
   a stale `claude/...` branch, so Vercel shipped r2. Both are now `main`
   — if a deploy ever shows an old APP_REV, check GitHub Settings →
   Default branch and Vercel Settings → Git → Production Branch first.
5. Prefix every commit message with `rNNN:` matching the new APP_REV.

## jannas.html IS the app
All user-facing changes go in jannas.html. No backend server — Supabase JS
client direct from the browser, RLS-gated, and everyone signs in with
Supabase Auth (r40, see "Login" below).

## Supabase project
`SUPABASE_URL` / `SUPABASE_ANON_KEY` near the top of jannas.html are wired
to the live project (`hcoslltuiltkkbqcgtzm`). Run `supabase/schema.sql`
against it (SQL Editor → New query) if the tables aren't there yet —
until that's done the app loads but every fetch/insert will fail.

## Data model
`clients` is a real table (id, name, phone, email, address) — not derived
from jobs. `jobs.client_id` and `notes.client_id` are foreign keys into it.
Job/note forms use a client picker (select existing, or "+ New client…"
inline). There's also now a dedicated "+ Add Client" button and ✏️ edit
per row on the Clients screen (owner-only, like Book/Edit Job) for
creating/editing a client without going through a job or note. Clicking
the client's avatar/name opens the same Edit Client modal (owner-only;
inert for cleaners, matching the Schedule slot click pattern).

`jobs.color` / `notes.color` were dropped from the original prototype's
mock data — badge and dot colors are derived client-side from `status`
(dotColor map) or a hash of the row's id (colorFor), not stored.

`cleaners` is a real table (id, name, phone, email, active, role) managed
on the Team screen (owner-only). `jobs.cleaner` stays free text (not a FK)
so existing job history survives roster changes — the Assign Cleaner
dropdown is just populated from `cleaners.filter(active)`.

`properties` is a real table (id, client_id FK, label, address) holding a
client's saved/named job-site addresses (e.g. a renter who has us clean
both their own unit and a second rental they manage) — managed inline
inside the (owner-only) Edit Client modal, no separate screen. `jobs.address`
stays free text (not a FK to this table either), exactly like
`jobs.cleaner` — the "Saved Property" dropdown in Book/Edit Job is a
one-way autofill convenience only, so editing/deleting a property never
retroactively touches already-booked jobs. New clients auto-seed a first
`properties` row from whatever address was typed at creation time (via
`resolveClientId()` for the ClientPicker's "+ New client…" inline path,
via `handleAddClient()` for the standalone Add Client modal, and via
`handleEditClientSave()` when an address is saved on a client that has no
properties yet — e.g. Invoice Simple imports, which arrive address-less) — that
insert is wrapped in its own non-fatal try/catch so a failure there never
blocks the client/job/note creation that triggered it.

## Address suggestions (AddressInput)
Every address field (Book/Edit Job, Add/Edit Client, ClientPicker's new
client, Edit Client's Add Property) is `<AddressInput value onChange>` —
a top-level component (not an inner one, so no remount-per-keystroke).
Type-ahead comes from Photon (photon.komoot.io, free OpenStreetMap data,
no key), debounced 300ms, min 4 chars, biased to Somers Point NJ and
boxed to NJ/PA/DE/NY/MD (`PHOTON_BIAS` / `PHOTON_BBOX`). It's a
convenience only: the value is still free text, and lookup failures are
swallowed, so if Photon is down people just type. Upgrade path if quality
is ever not enough: swap the fetch in `AddressInput` for Google Places.
Note: Claude's cloud sandbox can't reach photon.komoot.io, so test live.

## Importing clients from Invoice Simple
Janna's billing lives in Invoice Simple; its "Invoice Summary" .xlsx export
(copy in Google Drive → "Janna cleaning app" folder) was the source of the
Sep 30 2026 client import. Gotchas: it has TWO phone columns (`Mobile` and
`Phone`) — read both, prefer Mobile; the first import only read `Phone` and
dropped 5 numbers (fixed r22). It has NO address column — Janna sometimes
types the address into the client name (e.g. "Lisa Schatz 1705 Wesley"),
so split that into `address` and seed a `properties` row. One row per
invoice, so de-dupe clients by name.

## Live DB can be ahead of this repo — check before building
Cowork sessions have changed the live Supabase DB directly without leaving
files here (that happened Sep 30 2026 — copies now in
`supabase/cowork_20260930/005-009`, do NOT re-run them). Before any schema
work, compare `supabase_migrations.schema_migrations` on the live project
with the files in `supabase/`. Gotcha: the Supabase MCP asks the user to
confirm any SQL containing DELETE (even inside a function body) and times
out after 60s if nobody approves — put such SQL in a file and have the user
paste it into the SQL Editor (that's what `010b_finish_in_sql_editor.sql` was).

## Invoicing (owner-only, real login)
Tables (from the Cowork schema): `invoices` (invoice_number, invoice_date,
due_date, status sent/partial/paid/void/draft, subtotal, taxable_amount,
tax_rate as a FRACTION e.g. 0.06625, tax_amount, total, amount_paid,
`balance_due` GENERATED, source `invoice_simple_import` | `app`),
`invoice_items` (unit_price, `amount` GENERATED, sort_order, job_id),
`payments` (paid_date, method, reference), `accounts` + `ledger_entries`
(double-entry: invoice = Dr 1100 A/R / Cr 4000 Revenue / Cr 2100 Sales Tax;
payment = Dr 1000 Bank / Cr 1100 A/R). 83 Invoice Simple invoices + 76
payments were imported as totals only (no line items) — the app shows them
read-only (print/pay/delete, no Edit).

RLS: these tables have NO anon policy; only `authenticated` + `is_owner()`
(cleaners row with role owner whose `auth_user_id` = auth.uid()). So Janna
signs in with Supabase Auth (email+password at the r40 sign-in screen); a trigger links a new auth user to the cleaners row with the same
email (jannalflexer@gmail.com). IMPORTANT: once signed in, requests run as
`authenticated`, so the anon policies on clients/jobs/etc. no longer apply —
the owner policies cover them. A signed-in non-owner would see an EMPTY app,
which is why `handleSignIn` checks `rpc('is_owner')` and signs back out if
false. Switch user / Lock device also sign out.

All invoice writes go through RPCs (migration 010/010b, SECURITY INVOKER +
is_owner() check, one transaction each): `save_invoice(p jsonb)` (recomputes
totals server-side, replaces items, rewrites the invoice's ledger rows,
copies a qty-1 job line's rate onto `jobs.price`), `record_payment`,
`delete_payment`, `delete_invoice`. Never write these tables directly from
the client or the ledger will drift.

`jobs.price` (optional, anon-visible like the rest of jobs) + `lastPriceFor()`
= repeat-cleaning price memory: Book Job pre-fills the client's last priced
job (same address first) until the user types a price (`priceTouched`).
A completed job is "un-invoiced" when no `invoice_items.job_id` points at it.
Business name/address/phone/email, default terms and footer are
PLACEHOLDERS in the `BUSINESS` / `DEFAULT_TERMS` / `INVOICE_FOOTER`
constants (values in [brackets] render red on screen). Print/PDF uses
`window.print()` + an `@media print` block that shows only `.invoice-doc`.
Email = `mailto:` (user attaches the PDF). No online payments.

## Dashboard: Unpaid Invoices card (owner)
Signed-in owner sees outstanding total + the 5 oldest unpaid invoices
(due date, else invoice date), each opening the invoice; "View all" jumps
to Invoices with the Unpaid filter. Owner not signed in sees a sign-in
prompt; cleaners see nothing. Clients screen (r36) shows each client's
unpaid balance + count (`owedByClient`, owner session only — cleaners never
see money); tapping it opens Invoices → Unpaid searched to that client.
The recurrence/jobs column hides on phones (`.hide-sm`). Sales tax payments are deliberately NOT a
P&L expense (pass-through liability) — only NJ penalties/interest are.

## Google Calendar sync (r37, migration 013)
Janna schedules in her main Google calendar. TWO-WAY since r47 (was
read-only r37–r46) — see "App → Google" at the end of this section. No server: the signed-in owner's browser gets a 1-hour
calendar.readonly token via Google Identity Services (`getGoogleToken`,
cached in sessionStorage) using `GOOGLE_CLIENT_ID` (public OAuth web client
in Google Cloud project `jannas-cleaning-app`, owned by the user's Google
account; consent screen in Testing mode with jannalflexer@gmail.com as test
user; authorized JS origin https://jannas-cleaning-app.vercel.app only — so
the Connect flow can't be tested from a preview URL or locally). The client
secret is unused by design (token flow) — never commit it.
So sync runs on "↻ Sync now" or auto on load if this tab still has a valid
token — never in the background. `syncCalendar()` pulls -21/+120 days (r44: jobs and "Needs a client" only for events on/after `GCAL_JOBS_FROM` = 2026-12-17 — earlier work was billed in Invoice Simple, and the first sync's Oct–Dec calendar jobs were deleted so they can't be double-billed; the look-back only keeps existing jobs' status current) with
singleEvents+showDeleted, upserts `calendar_events` (id = Google instance
id), matches clients via `matchClient()` (remembered title alias in
`calendar_aliases` → client name in title → saved property / client street
"1705 wesley" in location), then `materializeJobs()` creates/updates jobs
keyed by `jobs.gcal_event_id` (unique). Google owns date/time/location/
cancellation; app-side price/cleaner/notes are kept. Ended events →
completed (billable); cancelled → cancelled. Repeating events: fetched
with singleEvents=true, so each occurrence is its own row/job (same title →
one "Needs a client" row). Occurrences Google stops returning inside the
window (series ended "this and following" / deleted) are marked cancelled
by the sync (r46) — Google doesn't always send those as cancelled. Repeating series frequency
from the master event's RRULE. Unmatched events show in Schedule →
"Needs a client", GROUPED BY TITLE (r43) — Assign applies to every event
with that title (+ Remember = alias for future ones); the picker also has "+ New client…" (r45,
`assignCalEventNewClient` — name prefilled from the title, property seeded
from the event location; needed because her calendar regulars weren't in
the 11 Invoice-Simple clients); "Not work" hides every
event with that title and saves the key in `app_settings.gcal.ignore_keys`
so future syncs skip it. Reality check (r43): Janna connected her MAIN
calendar (jannalflexer@gmail.com), not a dedicated work one — birthdays,
daycare, bills, doctor visits all mixed in (482 events, 61 titles on first
sync). So `isNonWorkEvent()` auto-skips Google's non-default eventTypes
(Contacts birthdays etc.) and birthday/anniversary titles, and
`dropCalJobs()` deletes un-invoiced jobs made from events that become
ignored (first sync turned "Jack Armstrong's birthday" into a job). `gcalSyncing` ref
prevents overlapping syncs (connect + auto-sync once doubled every job).
Bill from Schedule (Invoices top bar): month → completed un-invoiced jobs
grouped per client (optional one-per-property), creates invoices via
`save_invoice` with sequential numbers. Calendar events carry no prices —
first invoice per client sets them (save_invoice copies rate → jobs.price).
Settings live in `app_settings` key 'gcal' = {calendar_id, calendar_name,
last_sync, ignore_keys, pending_deletes}.

App → Google (r47, migration 015 `jobs.gcal_dirty`): scope is now
calendar.readonly + calendar.events (token cache key v2 so an old read-only
token is never used; Janna re-consents once). After Book / Edit / Delete /
cancel, `syncJobToGcal()` pushes using the tab's cached token only (no
popup — the user gesture is gone after the DB await); no token or an error
→ job gets `gcal_dirty=true` (or the event id goes into
`gcal.pending_deletes` for a deleted job). `syncCalendar()` calls
`flushGcalPushes()` FIRST (before pulling, so a stale Google copy can't
overwrite an app edit): pending deletes, cancelled+dirty jobs → delete
event, and every job dated ≥ GCAL_JOBS_FROM that's dirty or has no
gcal_event_id → `pushJobToGcal()`. New event: title = client name (+ type
if not Standard Clean), 2h default, America/New_York, notes + "Booked in
Janna's Cleaning app", extendedProperties.private.jannasJobId; a Weekly/
Bi-weekly/Monthly job creates a repeating event and links the job to its
FIRST instance (sync makes jobs for the rest; `seriesClient` maps master
id → client so they don't land in Needs a client). EXISTING event (often
one she typed): GET it, PATCH only start/end (keeping her real duration),
location, status — never her title/description. materializeJobs takes the
post-flush job list (`jobsNow`) — with the stale `jobs` closure it would
re-insert pushed events and hit the gcal_event_id unique constraint.
Deleting a job that has an event asks first ("also removed from Google"). Test with mock2.js-style fake `window.google` + fetch.

## Books tab (owner-only, signed in)
P&L (period presets + Accrual/Cash toggle, month-by-month breakdown), NJ
sales tax by quarter, and expenses — all computed client-side from
`ledger_entries` + `accounts` + `invoices` + `payments` (loaded via
`fetchAll()`, which pages past PostgREST's 1000-row cap — use it for any
table that grows). Accrual revenue = account 4000 ledger rows by entry_date;
cash revenue = each payment × (invoice subtotal ÷ total), i.e. pre-tax share.
Expenses: `expenses` table (migration 011) + `record_expense()` RPC posting
Dr expense account / Cr 1000 Bank. NJ sales tax payments are separate
(migration 012): tax card → "Pay NJ Sales Tax" → `record_tax_payment()`
posts Dr 2100 / Cr 1000 and stores `expenses.method` (Check|EFT),
`reference` (check # / EFT confirmation #) and `tax_period` ("Q3 2026").
"Paid to NJ" per quarter uses tax_period (a Q3 return is paid in Oct), not
the payment date. Tax payments are excluded from the Expenses list/P&L.
The Pay Sales Tax modal opens via `openTaxPay()` from BOTH the Books top bar
(next to + Expense, visible on Summary and General Ledger) and the tax card.
General Ledger view (Books → 📒 General Ledger): per account, opening
balance (entries before the period) → entries → closing, signed by the
account's normal side (asset/expense = debit); trial-balance check shows
period + all-time debits = credits; invoice/payment rows open the invoice.
Each account card is collapsible (r32): `glOpen` state, collapsed by default on
"All accounts", auto-open when one account is picked, header shows closing
balance, Expand/Collapse all buttons. The table body is hidden with CSS
(`.gl-closed`), NOT unmounted, so Print/PDF still shows every account. Deleting an expense
is a plain client delete — `ledger_entries.expense_id` is ON DELETE CASCADE.
"Bank" only reflects activity recorded in the app (no opening balance).
Print/PDF prints the `.print-area` wrapper (same @media print trick as
invoices).
Charts are hand-rolled SVG components (`ColumnChart`, `HBarChart`, no chart
library) following the dataviz method: palette slots blue `#2a78d6` /
orange `#eb6834` (validated CVD-safe on #fff), ≤24px bars with 4px rounded
data-ends, hairline grid, hover tooltips, legend for 2+ series, the tables
kept below each chart as the exact-number view. Revenue = blue, expenses =
orange everywhere. To preview the app with fake data in Playwright, swap
the CDN <script> tags for local node_modules copies and a mock
`window.supabase` (the sandbox can't reach unpkg/jsdelivr).

## Roles: owner vs cleaner
`cleaners.role` is `'owner'` or `'cleaner'` (default `'cleaner'` on every
new row, including self-adds via the picker — nobody can grant themselves
owner). `isOwner` is computed each render from `cleaners.find(c => c.id
=== currentUser.id)`, not cached in localStorage, so a role change takes
effect on the next data refresh without needing to re-auth that device.
Owner-only: Book Job, Edit/Delete Job, Add/Edit Client, and all of Team
(add/edit/deactivate cleaners, including who's owner). Everyone (owner +
cleaners): view all screens, mark a job complete, add notes (including the
"+ New client…" inline path in that modal, which is not owner-gated).
This is enforced both in the UI
(buttons/nav hidden) and inside the mutating handlers via `requireOwner()`,
and since r40 also by RLS (is_owner / is_staff policies, no anon access).
There is exactly one bootstrapping wrinkle: since Team is owner-gated and
new `cleaners` rows default to `'cleaner'`, the very first owner has to be
promoted directly in SQL (see `supabase/003_add_cleaner_role.sql`) — after
that, promotions/demotions can happen from the Edit Cleaner modal's Role
field.

## Schedule screen: calendar + list toggle
`scheduleView` (`'calendar'` default, or `'list'`) picks between a month
grid and the original day-grouped list — both read the same `scheduleDays`
map, and `renderDayPanel(date, dayJobs)` is the single shared renderer for
"a day's jobs" so the two views never drift apart. `calendarMonth` is a
`Date` always built via the numeric `Date(y, m, 1)` constructor (never
string-parsed) — that's a deliberate, different code path from this
file's usual `dateString + "T12:00:00"` idiom, which exists only to
defuse ambiguity when parsing a *stored* `"YYYY-MM-DD"` string; building a
Date from plain numbers has no such ambiguity, so don't "fix" it by adding
`T12:00:00` there. `selectedDate` defaults to today (calendar opens with
today's cell highlighted and its jobs already expanded below the grid).
The owner-only "+ Book this day" button is a *second* call site that
seeds `bookForm` (from `EMPTY_BOOK_FORM`, with `date` overridden) before
calling the existing `setShowBookModal(true)` — the topbar's "+ Book Job"
button is not the only way into that modal.

## Login (r40) — everyone signs in, no anon access
The old shared passphrase + "pick your name" device gate is GONE (it was UX
only; RLS let the public anon key read/write clients, jobs, notes,
properties and cleaners — and anyone could insert a role='owner' cleaner
with their email and sign up to become owner). Migration 014 dropped every
anon policy and revoked anon table/function privileges.

Flow: `SignInScreen` (top-level component) — Sign in / "First time? Set up
login" (signUp) / "Forgot password?" (resetPasswordForEmail; the
PASSWORD_RECOVERY auth event flips `recovery` and shows "Choose a new
password" → updateUser). Gotcha (r42): "Set up login" with an email that
ALREADY has a login returns success but Supabase sends NO email
(`user_repeated_signup` in auth logs) — Janna sat waiting for a
confirmation that never came. signUp now detects `user.identities.length
=== 0` and tells them to sign in / use Forgot password instead. A new auth user is linked to the `cleaners` row
with the same email by the `link_auth_user_to_cleaner` trigger, so to add a
team member Janna puts their EMAIL on the Team screen first, then they set
up their login. Signed in but no linked/active cleaners row → "Not on the
team yet" screen with Sign out (don't sign out from inside SignInScreen —
the auth re-render unmounts it and the message is lost; hit in r40 testing).

State: `authSession` = raw Supabase session. `currentCleaner` =
`cleaners.find(c => c.auth_user_id === authSession.user.id)`; `isOwner` from
its role; `session = isOwner ? authSession : null` — every money/invoice/
calendar check in the file still keys off `session`, so it means "owner
signed in". `openSignIn()` is now just an "Only Janna can do that" notice.
Avatar menu = Sign out (also clears the legacy jannas_trusted_v1 /
jannas_user_v1 localStorage keys). Recommended Supabase Auth setting:
"Confirm email" ON, so nobody can claim a not-yet-linked team email.

## portfolio/ (not part of the app)
Upwork portfolio screenshots (r39) taken from a fake-data preview
("Shoreline Cleaning Co.", mock supabase) — never real client data. Kept off
the live site via `.vercelignore`. Case study doc:
https://claude.ai/code/artifact/9cc77c0c-3a47-4abd-9dc5-4e3dede4e319

## Help tab (r48)
`renderHelp()` is the user guide built into the app (❓ Help, last nav item,
visible to everyone; owner-only sections hidden from cleaners). Collapsible
`<details className="help-sec">` sections, no state. The Google Calendar
card's "How this works" link opens it. KEEP IT CURRENT: when a feature's
behavior or a button label changes, update its Help section in the same
commit. (The shareable Docs version of the calendar guide is
https://claude.ai/artifact/JHssUkDpU9GwYdxCD8Mbvf — in-app Help is the
source of truth now.)

## Self-Update Protocol
Before every commit, ask: would a new session be confused by something
introduced here? If yes, update this file in the same commit.
