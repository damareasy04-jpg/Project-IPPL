-- Create the return item table.
-- Run in numeric filename order; safe to rerun after fixing an error. See supabase/sql-editor/README.md.

create table if not exists public.return_items (
    id uuid primary key default gen_random_uuid(),
    return_request_id uuid not null references public.return_requests(id) on delete cascade,
    loan_item_id uuid not null references public.loan_items(id),
    quantity integer not null check (quantity > 0),
    condition text not null default '',
    note text not null default '',
    created_at timestamptz not null default now()
);
