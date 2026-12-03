-- Create profile helpers, auth profile trigger, and profile update guard.
-- Run in numeric filename order; safe to rerun after fixing an error. See supabase/sql-editor/README.md.

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1
        from public.profiles
        where id = (select auth.uid())
          and role = 'Admin'
          and status = 'Aktif'
    );
$$;

revoke all on function public.is_admin() from public, anon;
grant execute on function public.is_admin() to authenticated;

create or replace function public.create_profile_for_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    profile_nim text := new.raw_user_meta_data ->> 'nim';
    profile_name text := new.raw_user_meta_data ->> 'name';
begin
    if profile_nim is null or profile_nim !~ '^[0-9]{8,20}$' then
        raise exception 'NPM/NIP harus berisi 8 sampai 20 digit.';
    end if;

    insert into public.profiles (id, nim, name, email, role, status, program_study, phone)
    values (
        new.id,
        profile_nim,
        coalesce(nullif(trim(profile_name), ''), new.email),
        new.email,
        'Mahasiswa',
        'Aktif',
        coalesce(new.raw_user_meta_data ->> 'program_study', ''),
        coalesce(new.raw_user_meta_data ->> 'phone', '')
    );

    return new;
end;
$$;

drop trigger if exists on_auth_user_created_profile on auth.users;
create trigger on_auth_user_created_profile
    after insert on auth.users
    for each row execute function public.create_profile_for_new_auth_user();

create or replace function public.guard_profile_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if (select auth.uid()) = old.id and not public.is_admin()
       and (new.nim is distinct from old.nim
            or new.email is distinct from old.email
            or new.role is distinct from old.role
            or new.status is distinct from old.status) then
        raise exception 'User tidak dapat mengubah identitas atau perannya sendiri.';
    end if;
    return new;
end;
$$;

drop trigger if exists profiles_guard_update on public.profiles;
create trigger profiles_guard_update
    before update on public.profiles
    for each row execute function public.guard_profile_update();
