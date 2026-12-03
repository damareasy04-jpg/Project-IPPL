-- Allow borrowers to cancel a loan that is pending or approved but not handed over.
-- Run after 20_loan_cloud_support.sql.

create or replace function public.guard_request_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if (select auth.uid()) = old.borrower_id and not public.is_admin() then
        if old.status not in ('Menunggu Persetujuan', 'Siap Diambil')
           or new.status <> 'Dibatalkan'
           or (to_jsonb(new) - 'status' - 'updated_at')
              is distinct from (to_jsonb(old) - 'status' - 'updated_at') then
            raise exception 'User hanya dapat membatalkan permintaan sebelum alat diserahkan.';
        end if;
    end if;
    return new;
end;
$$;

drop policy if exists "loan_requests_cancel_own_pending" on public.loan_requests;
drop policy if exists "loan_requests_cancel_own_unfulfilled" on public.loan_requests;
create policy "loan_requests_cancel_own_unfulfilled" on public.loan_requests
    for update to authenticated
    using (
        borrower_id = (select auth.uid())
        and status in ('Menunggu Persetujuan', 'Siap Diambil')
    )
    with check (
        borrower_id = (select auth.uid())
        and status = 'Dibatalkan'
    );
