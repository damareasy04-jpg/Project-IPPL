-- Create the notifications table.
-- Run in numeric filename order; safe to rerun after fixing an error. See supabase/sql-editor/README.md.

create table if not exists public.notifications (
    id uuid primary key default gen_random_uuid(),
    recipient_id uuid references public.profiles(id),
    recipient_role text not null check (recipient_role in ('Mahasiswa', 'Admin')),
    title text not null,
    description text not null default '',
    view_key text not null default 'dashboard',
    data jsonb not null default '{}'::jsonb,
    read_at timestamptz,
    created_at timestamptz not null default now(),
    check ((recipient_role = 'Admin' and recipient_id is null) or recipient_id is not null)
);
