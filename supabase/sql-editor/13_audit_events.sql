-- Create the audit events table.
-- Run in numeric filename order; safe to rerun after fixing an error. See supabase/sql-editor/README.md.

create table if not exists public.audit_events (
    id uuid primary key default gen_random_uuid(),
    actor_id uuid references public.profiles(id),
    action text not null,
    table_name text not null,
    record_id text,
    details jsonb not null default '{}'::jsonb,
    created_at timestamptz not null default now()
);
