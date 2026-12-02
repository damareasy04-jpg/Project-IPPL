# Supabase backend

This folder contains the initial database migration and the Edge Function used to preserve login by NPM/NIP or email.

## Important status

The backend files are a foundation; the current web application still reads and writes `localStorage`. Do not switch a production app to this schema until the frontend is migrated to Supabase and the database rules have been tested in a separate Supabase project.

The migration intentionally does not grant direct client inserts to `loan_requests` or `loan_items`. Loan requests must go through the database function `create_loan_request`, which checks the account, policy limits, and stock in one transaction.

## Apply to a test project

1. Confirm the policy values in `migrations/202612030001_initial_backend.sql`; the seeded limits and room capacities are current demo values.
2. Apply the migration once to a **test** Supabase project using the Supabase CLI (`supabase link` followed by `supabase db push`) or the Dashboard SQL Editor.
3. Deploy `functions/login-by-identifier` with the Supabase CLI. Supabase's Edge Function environment must provide `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY`.
4. Create an initial account, then promote that account to Admin from the SQL Editor after verifying its NPM/NIP:

   ```sql
   update public.profiles
   set role = 'Admin'
   where nim = 'NPM_ATAU_NIP_YANG_SUDAH_DIVERIFIKASI';
   ```

Never put `SUPABASE_SERVICE_ROLE_KEY` in browser code or commit it to the repository. The frontend integration, signup flow, file-storage policies, and end-to-end tests still need to be completed before using the backend.
