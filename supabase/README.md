# Supabase backend

This folder contains the initial database migration and the Edge Function used to preserve login by NPM/NIP or email.

## Frontend connection configuration

The site is currently plain HTML and JavaScript without a build step, so it cannot read a `.env` file in the browser. Set the project's root URL (for example, `https://<project-ref>.supabase.co`, without `/rest/v1`) and anon/publishable key in `src/js/supabase-config.js`. The frontend initializes the client as `window.kompasSupabase`.

The URL and anon/publishable key are public browser configuration, not secrets. Never put `SUPABASE_SERVICE_ROLE_KEY` in this file or any frontend code. Set that secret only in the Supabase Edge Function environment.

The configured frontend uses Supabase Auth for login and registration, and Supabase Database for the asset catalog, loan requests, and Admin loan decisions. Other application workflows (room bookings, returns, fines, issue reports, and most asset/user management) still use browser storage and are not yet synchronized across devices. Existing browser accounts and loan history are not automatically migrated.

The migration intentionally does not grant direct client inserts to `loan_requests` or `loan_items`. Loan requests must go through the database function `create_loan_request`, which checks the account, policy limits, and stock in one transaction.

## Deploy and test

1. Confirm the policy values in the migrations; the seeded limits and room capacities are current demo values.
2. Apply the migrations to a **test** Supabase project using either the Supabase CLI (`supabase link` followed by `supabase db push`) or the ordered Dashboard SQL Editor scripts. If you already ran scripts 01–19 in SQL Editor, run scripts 20 and 21; if you already ran script 20, only run script 21.
3. Configure Supabase Auth email settings and the allowed redirect URL for your deployed site.
4. Deploy `functions/login-by-identifier` with the Supabase CLI. The function needs `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY`; set any missing values as Edge Function secrets, never in the frontend.
5. Set `url` and `anonKey` in `src/js/supabase-config.js` to the project's URL and anon/publishable key.
6. Create an account through the app and confirm its email if email confirmation is enabled. Promote the verified account to Admin from the SQL Editor:

   ```sql
   update public.profiles
   set role = 'Admin'
   where nim = 'NPM_ATAU_NIP_YANG_SUDAH_DIVERIFIKASI';
   ```

7. Sign in to the Admin panel and confirm the asset catalog is present. If the `assets` table is empty, the first Admin sign-in copies the local starter catalog once; it does not overwrite existing database assets.
8. Test with two separate accounts/devices: register or sign in as a student, submit a loan, confirm it appears in the Admin panel, approve or reject it, then verify the updated status appears in the student portal.

Never put `SUPABASE_SERVICE_ROLE_KEY` in browser code or commit it to the repository. Do not use demo accounts for real users. The browser-storage workflows listed above still need backend migration before the entire application is shared across devices.

If applying SQL manually in the Dashboard SQL Editor, use the smaller ordered scripts in `sql-editor/README.md` instead of pasting the entire migration at once. Do not apply both the SQL Editor scripts and the CLI migration to the same project.
