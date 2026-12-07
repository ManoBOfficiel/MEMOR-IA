-- Memor'ia — schéma du forum, des comptes et de la modération.
-- À coller une fois dans le SQL Editor d'un projet Supabase vide.
--
-- Nommer un modérateur (UUID visible dans Authentication > Users) :
--   update public.profiles set role = 'moderator' where id = '00000000-0000-0000-0000-000000000000';
--
-- La liste des mots refusés doit rester la même que dans safety.js.

create extension if not exists pgcrypto;

create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated, service_role;

create or replace function private.fold_text(input text)
returns text
language plpgsql
immutable
as $$
declare
  value text := lower(coalesce(input, ''));
begin
  value := replace(value, chr(8217), '''');
  value := replace(value, chr(700), '''');
  value := replace(value, '`', '''');
  value := replace(value, chr(8203), '');
  value := replace(value, chr(8204), '');
  value := replace(value, chr(8205), '');
  value := replace(value, chr(65279), '');
  value := regexp_replace(value, '\s+', ' ', 'g');
  value := translate(
    value,
    'àáâäãåāéèêëēíìîïīóòôöõōúùûüūýÿçñ',
    'aaaaaaaeeeeeiiiiioooooouuuuuyycn'
  );
  return btrim(value);
end;
$$;

create or replace function private.contains_banned_term(input text)
returns boolean
language plpgsql
immutable
as $$
declare
  folded text := private.fold_text(input);
  term text;
  banned_terms text[] := array[
    'raciste',
    'racistes',
    'racisme',
    'nazi',
    'haine',
    'haineux',
    'haineuse',
    'insulte',
    'insultes',
    'vulgaire',
    'vulgaires',
    'mensonge',
    'mensonges',
    'malhonnete',
    'malhonnête'
  ];
begin
  foreach term in array banned_terms loop
    if position(private.fold_text(term) in folded) > 0 then
      return true;
    end if;
  end loop;
  return false;
end;
$$;

create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text not null default 'Membre',
  role text not null default 'member' check (role in ('member', 'moderator')),
  terms_accepted_at timestamptz,
  terms_version text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_display_name_len check (char_length(display_name) between 2 and 40)
);

create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null,
  body text not null,
  moderation_status text not null default 'visible' check (moderation_status in ('visible', 'flagged', 'hidden')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint posts_author_id_fkey foreign key (author_id) references public.profiles (id) on delete cascade
);

create table if not exists public.replies (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null,
  author_id uuid not null,
  body text not null,
  moderation_status text not null default 'visible' check (moderation_status in ('visible', 'flagged', 'hidden')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint replies_post_id_fkey foreign key (post_id) references public.posts (id) on delete cascade,
  constraint replies_author_id_fkey foreign key (author_id) references public.profiles (id) on delete cascade
);

create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null,
  target_type text not null check (target_type in ('post', 'reply', 'user')),
  target_id uuid not null,
  reason text not null,
  created_at timestamptz not null default now(),
  constraint reports_reporter_id_fkey foreign key (reporter_id) references public.profiles (id) on delete cascade,
  constraint reports_unique unique (reporter_id, target_type, target_id)
);

create table if not exists public.blocks (
  blocker_id uuid not null,
  blocked_id uuid not null,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  constraint blocks_distinct check (blocker_id <> blocked_id),
  constraint blocks_blocker_id_fkey foreign key (blocker_id) references public.profiles (id) on delete cascade,
  constraint blocks_blocked_id_fkey foreign key (blocked_id) references public.profiles (id) on delete cascade
);

create table if not exists public.suspensions (
  user_id uuid primary key,
  suspended_by uuid,
  reason text,
  created_at timestamptz not null default now(),
  constraint suspensions_user_id_fkey foreign key (user_id) references public.profiles (id) on delete cascade,
  constraint suspensions_suspended_by_fkey foreign key (suspended_by) references public.profiles (id) on delete set null,
  constraint suspensions_not_self check (suspended_by is null or suspended_by <> user_id)
);

create index if not exists posts_created_idx on public.posts (created_at desc);
create index if not exists posts_author_idx on public.posts (author_id);
create index if not exists replies_post_idx on public.replies (post_id, created_at);
create index if not exists replies_author_idx on public.replies (author_id);
create index if not exists reports_created_idx on public.reports (created_at desc);
create index if not exists blocks_blocked_idx on public.blocks (blocked_id);

create or replace function private.is_moderator()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'moderator'
  );
$$;

create or replace function private.is_suspended(uid uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.suspensions
    where user_id = uid
  );
$$;

create or replace function private.blocked_between(a uuid, b uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.blocks
    where (blocker_id = a and blocked_id = b)
       or (blocker_id = b and blocked_id = a)
  );
$$;

create or replace function private.can_contribute()
returns boolean
language sql
stable
security invoker
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid()
      and terms_accepted_at is not null
      and terms_version = '2026-12'
  )
  and not private.is_suspended(auth.uid());
$$;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  wanted text;
begin
  wanted := btrim(coalesce(new.raw_user_meta_data ->> 'display_name', ''));
  if char_length(wanted) < 2 or char_length(wanted) > 40 or private.contains_banned_term(wanted) then
    wanted := 'Membre';
  end if;
  insert into public.profiles (id, display_name, role)
  values (new.id, wanted, 'member')
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

create or replace function public.protect_profile()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'UPDATE' then
    new.id := old.id;
  end if;
  if auth.uid() is not null then
    if tg_op = 'INSERT' then
      new.role := 'member';
    else
      new.role := old.role;
    end if;
  end if;
  new.display_name := btrim(coalesce(new.display_name, ''));
  new.display_name := regexp_replace(new.display_name, '\s+', ' ', 'g');
  if tg_op = 'INSERT' and (char_length(new.display_name) < 2 or char_length(new.display_name) > 40 or private.contains_banned_term(new.display_name)) then
    new.display_name := 'Membre';
  end if;
  if char_length(new.display_name) < 2 or char_length(new.display_name) > 40 then
    raise exception 'Nom invalide';
  end if;
  if private.contains_banned_term(new.display_name) then
    raise exception 'Nom refusé';
  end if;
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists profiles_protect on public.profiles;
create trigger profiles_protect
  before insert or update on public.profiles
  for each row execute function public.protect_profile();

create or replace function public.prepare_message()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  new.body := btrim(coalesce(new.body, ''));
  if char_length(new.body) < 1 or char_length(new.body) > 2000 then
    raise exception 'Message invalide';
  end if;
  if private.contains_banned_term(new.body) then
    raise exception 'Contenu interdit';
  end if;
  if tg_op = 'INSERT' then
    if auth.uid() is not null then
      new.author_id := auth.uid();
      new.moderation_status := 'visible';
      if tg_table_name = 'posts' and (
        select count(*) from public.posts
        where author_id = auth.uid() and created_at > now() - interval '1 hour'
      ) >= 20 then
        raise exception 'Trop de messages';
      end if;
      if tg_table_name = 'replies' and (
        select count(*) from public.replies
        where author_id = auth.uid() and created_at > now() - interval '1 hour'
      ) >= 40 then
        raise exception 'Trop de messages';
      end if;
    elsif new.moderation_status is null then
      new.moderation_status := 'visible';
    end if;
  elsif auth.uid() is not null then
    new.author_id := old.author_id;
    new.created_at := old.created_at;
    if not private.is_moderator()
      and not (old.moderation_status = 'visible' and new.moderation_status = 'flagged') then
      new.moderation_status := old.moderation_status;
    end if;
  end if;
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists posts_prepare on public.posts;
create trigger posts_prepare
  before insert or update on public.posts
  for each row execute function public.prepare_message();

drop trigger if exists replies_prepare on public.replies;
create trigger replies_prepare
  before insert or update on public.replies
  for each row execute function public.prepare_message();

create or replace function public.prepare_report()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is not null then
    new.reporter_id := auth.uid();
  end if;
  new.reason := btrim(coalesce(new.reason, ''));
  if char_length(new.reason) < 3 or char_length(new.reason) > 500 then
    raise exception 'Message invalide';
  end if;
  if private.contains_banned_term(new.reason) then
    raise exception 'Contenu interdit';
  end if;
  if new.target_type = 'post' then
    if not exists (select 1 from public.posts where id = new.target_id) then
      raise exception 'Contenu introuvable';
    end if;
    if exists (select 1 from public.posts where id = new.target_id and author_id = auth.uid()) then
      raise exception 'Action impossible';
    end if;
  elsif new.target_type = 'reply' then
    if not exists (select 1 from public.replies where id = new.target_id) then
      raise exception 'Contenu introuvable';
    end if;
    if exists (select 1 from public.replies where id = new.target_id and author_id = auth.uid()) then
      raise exception 'Action impossible';
    end if;
  elsif new.target_type = 'user' then
    if not exists (select 1 from public.profiles where id = new.target_id) then
      raise exception 'Contenu introuvable';
    end if;
    if new.target_id = auth.uid() then
      raise exception 'Action impossible';
    end if;
  else
    raise exception 'Action impossible';
  end if;
  return new;
end;
$$;

drop trigger if exists reports_prepare on public.reports;
create trigger reports_prepare
  before insert on public.reports
  for each row execute function public.prepare_report();

create or replace function public.apply_report()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.target_type = 'post' then
    update public.posts
      set moderation_status = 'flagged'
      where id = new.target_id and moderation_status = 'visible';
  elsif new.target_type = 'reply' then
    update public.replies
      set moderation_status = 'flagged'
      where id = new.target_id and moderation_status = 'visible';
  end if;
  return new;
end;
$$;

drop trigger if exists reports_apply on public.reports;
create trigger reports_apply
  after insert on public.reports
  for each row execute function public.apply_report();

create or replace function public.prepare_block()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is not null then
    new.blocker_id := auth.uid();
  end if;
  if new.blocker_id = new.blocked_id then
    raise exception 'Action impossible';
  end if;
  return new;
end;
$$;

drop trigger if exists blocks_prepare on public.blocks;
create trigger blocks_prepare
  before insert on public.blocks
  for each row execute function public.prepare_block();

alter table public.profiles enable row level security;
alter table public.posts enable row level security;
alter table public.replies enable row level security;
alter table public.reports enable row level security;
alter table public.blocks enable row level security;
alter table public.suspensions enable row level security;

revoke all on public.profiles, public.posts, public.replies, public.reports, public.blocks, public.suspensions from public, anon;
grant select, insert, update, delete on public.profiles to authenticated;
grant select, insert, update, delete on public.posts to authenticated;
grant select, insert, update, delete on public.replies to authenticated;
grant select, insert on public.reports to authenticated;
grant select, insert, delete on public.blocks to authenticated;
grant select, insert, delete on public.suspensions to authenticated;

grant execute on function private.fold_text(text) to authenticated;
grant execute on function private.contains_banned_term(text) to authenticated;
grant execute on function private.is_moderator() to authenticated;
grant execute on function private.is_suspended(uuid) to authenticated;
grant execute on function private.blocked_between(uuid, uuid) to authenticated;
grant execute on function private.can_contribute() to authenticated;

drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles
  for select to authenticated
  using (true);

drop policy if exists profiles_insert on public.profiles;
create policy profiles_insert on public.profiles
  for insert to authenticated
  with check (id = auth.uid());

drop policy if exists profiles_update on public.profiles;
create policy profiles_update on public.profiles
  for update to authenticated
  using (id = auth.uid())
  with check (id = auth.uid());

drop policy if exists posts_select on public.posts;
create policy posts_select on public.posts
  for select to authenticated
  using (
    private.is_moderator()
    or author_id = auth.uid()
    or (
      moderation_status = 'visible'
      and not private.blocked_between(auth.uid(), author_id)
    )
  );

drop policy if exists posts_insert on public.posts;
create policy posts_insert on public.posts
  for insert to authenticated
  with check (
    author_id = auth.uid()
    and moderation_status = 'visible'
    and private.can_contribute()
  );

drop policy if exists posts_update on public.posts;
create policy posts_update on public.posts
  for update to authenticated
  using (author_id = auth.uid() or private.is_moderator())
  with check (author_id = auth.uid() or private.is_moderator());

drop policy if exists posts_delete on public.posts;
create policy posts_delete on public.posts
  for delete to authenticated
  using (author_id = auth.uid() or private.is_moderator());

drop policy if exists replies_select on public.replies;
create policy replies_select on public.replies
  for select to authenticated
  using (
    private.is_moderator()
    or author_id = auth.uid()
    or (
      moderation_status = 'visible'
      and not private.blocked_between(auth.uid(), author_id)
    )
  );

drop policy if exists replies_insert on public.replies;
create policy replies_insert on public.replies
  for insert to authenticated
  with check (
    author_id = auth.uid()
    and moderation_status = 'visible'
    and private.can_contribute()
    and exists (
      select 1 from public.posts p
      where p.id = post_id
        and (p.moderation_status = 'visible' or p.author_id = auth.uid() or private.is_moderator())
        and not private.blocked_between(auth.uid(), p.author_id)
    )
  );

drop policy if exists replies_update on public.replies;
create policy replies_update on public.replies
  for update to authenticated
  using (author_id = auth.uid() or private.is_moderator())
  with check (author_id = auth.uid() or private.is_moderator());

drop policy if exists replies_delete on public.replies;
create policy replies_delete on public.replies
  for delete to authenticated
  using (author_id = auth.uid() or private.is_moderator());

drop policy if exists reports_select on public.reports;
create policy reports_select on public.reports
  for select to authenticated
  using (reporter_id = auth.uid() or private.is_moderator());

drop policy if exists reports_insert on public.reports;
create policy reports_insert on public.reports
  for insert to authenticated
  with check (reporter_id = auth.uid() and private.can_contribute());

drop policy if exists blocks_select on public.blocks;
create policy blocks_select on public.blocks
  for select to authenticated
  using (blocker_id = auth.uid() or private.is_moderator());

drop policy if exists blocks_insert on public.blocks;
create policy blocks_insert on public.blocks
  for insert to authenticated
  with check (
    blocker_id = auth.uid()
    and blocked_id <> auth.uid()
    and private.can_contribute()
  );

drop policy if exists blocks_delete on public.blocks;
create policy blocks_delete on public.blocks
  for delete to authenticated
  using (blocker_id = auth.uid());

drop policy if exists suspensions_select on public.suspensions;
create policy suspensions_select on public.suspensions
  for select to authenticated
  using (user_id = auth.uid() or private.is_moderator());

drop policy if exists suspensions_insert on public.suspensions;
create policy suspensions_insert on public.suspensions
  for insert to authenticated
  with check (
    private.is_moderator()
    and suspended_by = auth.uid()
    and user_id <> auth.uid()
  );

drop policy if exists suspensions_delete on public.suspensions;
create policy suspensions_delete on public.suspensions
  for delete to authenticated
  using (private.is_moderator());

notify pgrst, 'reload schema';
