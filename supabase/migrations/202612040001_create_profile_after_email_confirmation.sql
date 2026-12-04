-- Keep unverified signups out of the application's public profile table.
-- Supabase Auth still stores pending accounts so it can issue confirmation links.

delete from public.profiles as profile
using auth.users as auth_user
where profile.id = auth_user.id
  and auth_user.email_confirmed_at is null
  and auth_user.invited_at is null;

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
    if new.email_confirmed_at is null and new.invited_at is null then
        return new;
    end if;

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
    )
    on conflict (id) do nothing;

    return new;
end;
$$;

drop trigger if exists on_auth_user_created_profile on auth.users;
create trigger on_auth_user_created_profile
    after insert on auth.users
    for each row execute function public.create_profile_for_new_auth_user();

drop trigger if exists on_auth_user_confirmed_profile on auth.users;
create trigger on_auth_user_confirmed_profile
    after update of email_confirmed_at on auth.users
    for each row execute function public.create_profile_for_new_auth_user();
