-- Create the assets table.
-- Run in numeric filename order; safe to rerun after fixing an error. See supabase/sql-editor/README.md.

create table if not exists public.assets (
    id text primary key,
    name text not null,
    category text not null default '',
    location text not null default '',
    total integer not null default 0 check (total >= 0),
    damaged integer not null default 0 check (damaged >= 0),
    lost integer not null default 0 check (lost >= 0),
    price numeric(14, 2) not null default 0 check (price >= 0),
    status text not null default 'Tersedia',
    details jsonb not null default '{}'::jsonb,
    is_deleted boolean not null default false,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    check (damaged + lost <= total)
);
