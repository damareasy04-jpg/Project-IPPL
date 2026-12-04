# Supabase backend

This folder contains the database migrations and Edge Functions for login by NPM/NIP or email, pre-verification registration through Resend, Admin invitations, and one-time demo Admin bootstrap.

## Frontend connection configuration

The site is plain HTML and JavaScript, so it cannot read Environment Variables directly in the browser. For Vercel, set `SUPABASE_URL` (the project root, without `/rest/v1`) and `SUPABASE_ANON_KEY` (publishable or legacy anon key) in Project Settings. `scripts/build-vercel.js` writes them into the generated static output during the Vercel build. For local direct use, `src/js/config/supabase-config.js` is intentionally empty and the app uses local browser storage unless you fill it manually.

The URL and anon/publishable key are public browser configuration, not secrets. Never put `SUPABASE_SERVICE_ROLE_KEY` in this file or any frontend code. Set that secret only in the Supabase Edge Function environment.

When all migrations through `202612040001_create_profile_after_email_confirmation.sql` (or SQL Editor scripts 01–25) are applied, the application uses Supabase for authentication and operational data: assets, loans, bookings, returns, fines, issue reports, notifications, profiles, announcements, and procurement. Browser-only backup/restore and existing browser data are not synchronized or automatically migrated.

The migration intentionally does not grant direct client inserts to `loan_requests` or `loan_items`. Loan requests must go through the database function `create_loan_request`, which checks the account, policy limits, and stock in one transaction.

## Deploy and test

1. Confirm the policy values in the migrations; the seeded limits and room capacities are current demo values.
2. Apply migrations to a **test** Supabase project using either the Supabase CLI (`supabase link` followed by `supabase db push`) or the ordered Dashboard SQL Editor scripts. If scripts 01–21 were already applied, continue with 22–25. Do not mix the SQL Editor route with CLI migrations on the same project.
3. Configure the Supabase Auth Site URL and allowed Redirect URLs for password recovery and Admin invitations. Configure a Resend account and verify its sender domain. Ordinary registration uses Resend to send a short-lived, encrypted verification link; it does not call Supabase Auth or write a user row before the link is opened. After the link is opened, the user sets a password and the Edge Function creates an email-confirmed Auth user and profile.
4. Deploy the Edge Functions:

   ```powershell
   supabase link --project-ref <project-ref-from-SUPABASE_URL>
   supabase functions deploy login-by-identifier
   supabase functions deploy admin-invite-user
   supabase functions deploy start-user-registration --no-verify-jwt
   supabase functions deploy complete-user-registration --no-verify-jwt
   ```

   The project ref must match the Supabase URL generated into the Vercel frontend; linking to a different project will leave the deployed site unable to find the functions. The registration endpoints are intentionally callable before login; their encrypted verification token expires after 30 minutes. Set these Edge Function secrets in the same Supabase project through its Dashboard or CLI: `SUPABASE_SERVICE_ROLE_KEY`, `RESEND_API_KEY`, `RESEND_FROM_EMAIL` (a sender verified in Resend), `REGISTRATION_TOKEN_SECRET` (at least 32 random bytes), and `REGISTRATION_APP_URL` (the deployed login page URL, such as `https://example.com/index.html`). Never put these secrets in frontend files, source control, or chat. Deploy the two registration functions with `--no-verify-jwt`; all other functions keep their existing JWT requirements. Since the endpoints can send email, keep the Resend key private and configure appropriate sending limits for the Resend account.
5. To create the fixed, email-confirmed demo Admin without sending a verification email, deploy `bootstrap-demo-admin` only for the initial setup:

   ```powershell
   supabase functions deploy bootstrap-demo-admin
   ```

   Ensure the database grants `service_role` `SELECT` and `UPDATE` on `public.profiles` (included in migrations 001/004 and SQL Editor scripts 18/24). For a project where those scripts were already applied, run `grant select, update on public.profiles to service_role;` once in the SQL Editor. Set `SUPABASE_SERVICE_ROLE_KEY` and a private, random `BOOTSTRAP_ADMIN_SECRET` of at least 32 characters in the Supabase Edge Function secrets. Do not put either value in frontend code, the repository, or this chat. Invoke the function once from the Supabase Dashboard's Edge Function tester with the `x-bootstrap-secret` header and a JSON body containing a new password of at least 12 characters. The optional `nim` body field defaults to the local demo Admin NIM `198001012005`; use a different unused 8–20 digit NIM if that one is already taken. The function only creates `admin@uir.ac.id`, confirms its email, and sets its profile role to `Admin`. It rejects duplicate accounts and does not return or log the password.

   After a successful invocation, remove the `BOOTSTRAP_ADMIN_SECRET` and delete or disable this bootstrap function. Keep normal account creation on the authenticated Admin invitation flow.
6. For Vercel deployment, set `SUPABASE_URL` and `SUPABASE_ANON_KEY` in Vercel Project Settings and redeploy; the build generates `src/js/config/supabase-config.js` in `dist`. Do not add a service-role key to Vercel's frontend build variables.
7. Create ordinary accounts through the app. A request sends a Resend verification link but creates no row in `auth.users` or `public.profiles`; after the link opens, the user sets a password and the account is created. If the address does not exist or cannot receive email, no account is created because verification cannot be completed. Resend may accept a message before a later delivery bounce, so the UI says the account has not yet been created. Admin-invited accounts retain the separate Supabase invitation workflow. Registration is disabled in local-only mode. Old unverified self-signup Auth accounts from the previous flow are removed only after the owner completes the new verification flow; other old pending rows can be reviewed and deleted by an Admin. Promote an existing account to Admin from the SQL Editor:

   ```sql
   update public.profiles
   set role = 'Admin'
   where nim = 'NPM_ATAU_NIP_YANG_SUDAH_DIVERIFIKASI';
   ```
8. Sign in to the Admin panel and check the database has the assets and profiles you expect. Existing browser data is not automatically imported.
9. Test with separate Admin and student accounts/devices: create a booking and loan, approve them in Admin, submit a return and a report, and verify statuses/notifications from the other account.

Never put `SUPABASE_SERVICE_ROLE_KEY` in browser code or commit it to the repository. Do not use demo accounts for real users. Existing accounts must be created or invited again; legacy browser data needs a separately reviewed import. The live project connection and SQL execution have not been verified from this repository.

If applying SQL manually in the Dashboard SQL Editor, use the smaller ordered scripts in `sql-editor/README.md` instead of pasting the entire migration at once. Do not apply both the SQL Editor scripts and the CLI migration to the same project.
