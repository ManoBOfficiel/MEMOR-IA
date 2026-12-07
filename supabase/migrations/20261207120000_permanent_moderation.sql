-- Memor'ia — conservation sans expiration, modération réversible.
-- Exécuter dans le SQL Editor après supabase/schema.sql.
-- Répétable. Aucune durée de vie et aucune suppression planifiée.

update public.posts set moderation_status = 'hidden' where moderation_status = 'flagged';
update public.replies set moderation_status = 'hidden' where moderation_status = 'flagged';
update public.testimonies set moderation_status = 'hidden' where moderation_status = 'flagged';

alter table public.posts drop constraint if exists posts_moderation_status_check;
alter table public.posts add constraint posts_moderation_status_check
  check (moderation_status in ('visible', 'hidden', 'removed'));
alter table public.replies drop constraint if exists replies_moderation_status_check;
alter table public.replies add constraint replies_moderation_status_check
  check (moderation_status in ('visible', 'hidden', 'removed'));
alter table public.testimonies drop constraint if exists testimonies_moderation_status_check;
alter table public.testimonies add constraint testimonies_moderation_status_check
  check (moderation_status in ('visible', 'hidden', 'removed'));

alter table public.posts add column if not exists removed_by uuid references public.profiles (id) on delete set null;
alter table public.posts add column if not exists removed_at timestamptz;
alter table public.posts add column if not exists removal_reason text;
alter table public.replies add column if not exists removed_by uuid references public.profiles (id) on delete set null;
alter table public.replies add column if not exists removed_at timestamptz;
alter table public.replies add column if not exists removal_reason text;
alter table public.testimonies add column if not exists removed_by uuid references public.profiles (id) on delete set null;
alter table public.testimonies add column if not exists removed_at timestamptz;
alter table public.testimonies add column if not exists removal_reason text;
alter table public.profiles add column if not exists anonymized_at timestamptz;

alter table public.profiles drop constraint if exists profiles_id_fkey;

create table if not exists public.moderators (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  email text,
  is_admin boolean not null default false,
  created_at timestamptz not null default now()
);

insert into public.moderators (user_id, email, is_admin)
select id, null, true from public.profiles where role = 'moderator'
on conflict (user_id) do nothing;

create table if not exists public.guestbook_entries (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null,
  loved_one_label text,
  signer_name text,
  body text not null,
  moderation_status text not null default 'visible' check (moderation_status in ('visible', 'hidden', 'removed')),
  removed_by uuid references public.profiles (id) on delete set null,
  removed_at timestamptz,
  removal_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.guestbook_entries drop constraint if exists guestbook_entries_author_id_fkey;
alter table public.guestbook_entries
  add constraint guestbook_entries_author_id_fkey
  foreign key (author_id) references public.profiles (id) on delete cascade;

create index if not exists guestbook_entries_created_idx on public.guestbook_entries (created_at desc);
create index if not exists guestbook_entries_author_idx on public.guestbook_entries (author_id);

alter table public.reports drop constraint if exists reports_target_type_check;
alter table public.reports add constraint reports_target_type_check
  check (target_type in ('post', 'reply', 'user', 'testimony', 'guestbook'));

create or replace function private.is_moderator()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.moderators where user_id = auth.uid())
      or exists (select 1 from public.profiles where id = auth.uid() and role = 'moderator');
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
      and anonymized_at is null
      and terms_accepted_at is not null
      and terms_version = '2026-12-07'
  )
  and not private.is_suspended(auth.uid());
$$;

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
  if auth.uid() is not null
     and coalesce(current_setting('memoria.account_deletion', true), '') <> 'on'
     and coalesce(current_setting('memoria.sync_role', true), '') <> 'on' then
    if tg_op = 'INSERT' then new.role := 'member'; else new.role := old.role; end if;
  end if;
  new.display_name := regexp_replace(btrim(coalesce(new.display_name, '')), '\s+', ' ', 'g');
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

create or replace function public.sync_moderator_role()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform set_config('memoria.sync_role', 'on', true);
  if tg_op = 'DELETE' then
    update public.profiles set role = 'member' where id = old.user_id and anonymized_at is null;
    return old;
  end if;
  update public.profiles set role = 'moderator' where id = new.user_id;
  return new;
end;
$$;

drop trigger if exists moderators_sync_role on public.moderators;
create trigger moderators_sync_role
  after insert or delete on public.moderators
  for each row execute function public.sync_moderator_role();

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
    if auth.uid() is not null then new.author_id := auth.uid(); end if;
    new.moderation_status := 'visible';
    new.removed_by := null;
    new.removed_at := null;
    new.removal_reason := null;
    if auth.uid() is not null and tg_table_name = 'posts' and (
      select count(*) from public.posts where author_id = auth.uid() and created_at > now() - interval '1 hour'
    ) >= 20 then raise exception 'Trop de messages'; end if;
    if auth.uid() is not null and tg_table_name = 'replies' and (
      select count(*) from public.replies where author_id = auth.uid() and created_at > now() - interval '1 hour'
    ) >= 40 then raise exception 'Trop de messages'; end if;
  elsif auth.uid() is not null then
    new.author_id := old.author_id;
    new.created_at := old.created_at;
    if private.is_moderator() then
      if new.moderation_status in ('hidden', 'removed') and new.moderation_status is distinct from old.moderation_status then
        new.removed_by := auth.uid();
        new.removed_at := now();
        if new.removal_reason is null or btrim(new.removal_reason) = '' then
          new.removal_reason := case when new.moderation_status = 'hidden' then 'Masqué par la modération' else 'Retiré par la modération' end;
        end if;
      elsif new.moderation_status = 'visible' then
        new.removed_by := null; new.removed_at := null; new.removal_reason := null;
      end if;
    elsif auth.uid() = old.author_id and new.moderation_status = 'removed' then
      new.removed_by := auth.uid();
      new.removed_at := now();
      if new.removal_reason is null or btrim(new.removal_reason) = '' then
        new.removal_reason := 'Suppression par l’auteur';
      end if;
    else
      new.moderation_status := old.moderation_status;
      new.removed_by := old.removed_by;
      new.removed_at := old.removed_at;
      new.removal_reason := old.removal_reason;
    end if;
  end if;
  new.updated_at := now();
  return new;
end;
$$;

create or replace function public.prepare_testimony()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  new.title := btrim(coalesce(new.title, ''));
  new.body := btrim(coalesce(new.body, ''));
  new.loved_one_label := nullif(regexp_replace(btrim(coalesce(new.loved_one_label, '')), '\s+', ' ', 'g'), '');
  if char_length(new.title) < 2 or char_length(new.title) > 120 or char_length(new.body) < 1 or char_length(new.body) > 4000 then
    raise exception 'Message invalide';
  end if;
  if private.contains_banned_term(new.title) or private.contains_banned_term(new.body) then
    raise exception 'Contenu interdit';
  end if;
  if new.loved_one_label is not null and (char_length(new.loved_one_label) > 80 or private.contains_banned_term(new.loved_one_label)) then
    raise exception 'Contenu interdit';
  end if;
  if new.experience_date is not null and new.experience_date > current_date then
    raise exception 'Message invalide';
  end if;
  if new.audio_path is not null and auth.uid() is not null and new.audio_path not like auth.uid()::text || '/%' then
    raise exception 'Action impossible';
  end if;
  if tg_op = 'INSERT' then
    if auth.uid() is not null then
      new.author_id := auth.uid();
      if (select count(*) from public.testimonies where author_id = auth.uid() and created_at > now() - interval '1 hour') >= 10 then
        raise exception 'Trop de messages';
      end if;
    end if;
    new.moderation_status := 'visible';
    new.removed_by := null; new.removed_at := null; new.removal_reason := null;
  elsif auth.uid() is not null then
    new.author_id := old.author_id;
    new.created_at := old.created_at;
    if private.is_moderator() then
      if new.moderation_status in ('hidden', 'removed') and new.moderation_status is distinct from old.moderation_status then
        new.removed_by := auth.uid(); new.removed_at := now();
        if new.removal_reason is null or btrim(new.removal_reason) = '' then
          new.removal_reason := case when new.moderation_status = 'hidden' then 'Masqué par la modération' else 'Retiré par la modération' end;
        end if;
      elsif new.moderation_status = 'visible' then
        new.removed_by := null; new.removed_at := null; new.removal_reason := null;
      end if;
    elsif auth.uid() = old.author_id and new.moderation_status = 'removed' then
      new.removed_by := auth.uid(); new.removed_at := now();
      if new.removal_reason is null or btrim(new.removal_reason) = '' then new.removal_reason := 'Suppression par l’auteur'; end if;
    else
      new.moderation_status := old.moderation_status;
      new.removed_by := old.removed_by; new.removed_at := old.removed_at; new.removal_reason := old.removal_reason;
    end if;
  end if;
  new.updated_at := now();
  return new;
end;
$$;

create or replace function public.prepare_guestbook()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  new.body := btrim(coalesce(new.body, ''));
  new.signer_name := nullif(regexp_replace(btrim(coalesce(new.signer_name, '')), '\s+', ' ', 'g'), '');
  new.loved_one_label := nullif(regexp_replace(btrim(coalesce(new.loved_one_label, '')), '\s+', ' ', 'g'), '');
  if char_length(new.body) < 1 or char_length(new.body) > 1000 then raise exception 'Message invalide'; end if;
  if private.contains_banned_term(new.body) or (new.signer_name is not null and private.contains_banned_term(new.signer_name)) then
    raise exception 'Contenu interdit';
  end if;
  if tg_op = 'INSERT' then
    if auth.uid() is not null then new.author_id := auth.uid(); end if;
    new.moderation_status := 'visible';
    new.removed_by := null; new.removed_at := null; new.removal_reason := null;
  elsif auth.uid() is not null then
    new.author_id := old.author_id;
    new.created_at := old.created_at;
    if private.is_moderator() then
      if new.moderation_status in ('hidden', 'removed') and new.moderation_status is distinct from old.moderation_status then
        new.removed_by := auth.uid(); new.removed_at := now();
        if new.removal_reason is null or btrim(new.removal_reason) = '' then
          new.removal_reason := case when new.moderation_status = 'hidden' then 'Masqué par la modération' else 'Retiré par la modération' end;
        end if;
      elsif new.moderation_status = 'visible' then
        new.removed_by := null; new.removed_at := null; new.removal_reason := null;
      end if;
    elsif auth.uid() = old.author_id and new.moderation_status = 'removed' then
      new.removed_by := auth.uid(); new.removed_at := now();
      if new.removal_reason is null or btrim(new.removal_reason) = '' then new.removal_reason := 'Suppression par l’auteur'; end if;
    else
      new.moderation_status := old.moderation_status;
      new.removed_by := old.removed_by; new.removed_at := old.removed_at; new.removal_reason := old.removal_reason;
    end if;
  end if;
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists guestbook_entries_prepare on public.guestbook_entries;
create trigger guestbook_entries_prepare
  before insert or update on public.guestbook_entries
  for each row execute function public.prepare_guestbook();

create or replace function public.prepare_report()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is not null then new.reporter_id := auth.uid(); end if;
  new.reason := btrim(coalesce(new.reason, ''));
  if char_length(new.reason) < 3 or char_length(new.reason) > 500 then raise exception 'Message invalide'; end if;
  if private.contains_banned_term(new.reason) then raise exception 'Contenu interdit'; end if;
  if new.target_type = 'post' then
    if not exists (select 1 from public.posts where id = new.target_id) then raise exception 'Contenu introuvable'; end if;
    if exists (select 1 from public.posts where id = new.target_id and author_id = auth.uid()) then raise exception 'Action impossible'; end if;
  elsif new.target_type = 'reply' then
    if not exists (select 1 from public.replies where id = new.target_id) then raise exception 'Contenu introuvable'; end if;
    if exists (select 1 from public.replies where id = new.target_id and author_id = auth.uid()) then raise exception 'Action impossible'; end if;
  elsif new.target_type = 'testimony' then
    if not exists (select 1 from public.testimonies where id = new.target_id) then raise exception 'Contenu introuvable'; end if;
    if exists (select 1 from public.testimonies where id = new.target_id and author_id = auth.uid()) then raise exception 'Action impossible'; end if;
  elsif new.target_type = 'guestbook' then
    if not exists (select 1 from public.guestbook_entries where id = new.target_id) then raise exception 'Contenu introuvable'; end if;
    if exists (select 1 from public.guestbook_entries where id = new.target_id and author_id = auth.uid()) then raise exception 'Action impossible'; end if;
  elsif new.target_type = 'user' then
    if not exists (select 1 from public.profiles where id = new.target_id) then raise exception 'Contenu introuvable'; end if;
    if new.target_id = auth.uid() then raise exception 'Action impossible'; end if;
  else
    raise exception 'Action impossible';
  end if;
  return new;
end;
$$;

-- Un signalement reste dans la file. Il ne retire pas le message tout seul.
create or replace function public.apply_report()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  return new;
end;
$$;

create or replace function public.delete_my_account(mode text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then raise exception 'auth'; end if;
  if mode not in ('anonymize', 'delete_messages') then raise exception 'Message invalide'; end if;
  perform set_config('memoria.account_deletion', 'on', true);
  delete from public.moderators where user_id = uid;
  if mode = 'delete_messages' then
    delete from public.replies where author_id = uid;
    delete from public.posts where author_id = uid;
    delete from public.testimony_reactions where user_id = uid;
    delete from public.testimonies where author_id = uid;
    delete from public.guestbook_entries where author_id = uid;
    delete from public.reports where reporter_id = uid;
    delete from public.blocks where blocker_id = uid or blocked_id = uid;
    delete from public.suspensions where user_id = uid or suspended_by = uid;
    delete from public.profiles where id = uid;
  else
    update public.profiles
      set role = 'member', display_name = 'Membre parti', anonymized_at = now(), terms_accepted_at = null
      where id = uid;
  end if;
  delete from auth.users where id = uid;
end;
$$;

revoke all on function public.delete_my_account(text) from public, anon;
grant execute on function public.delete_my_account(text) to authenticated;

alter table public.guestbook_entries enable row level security;
alter table public.moderators enable row level security;
revoke all on public.guestbook_entries, public.moderators from public, anon;
grant select, insert, update, delete on public.guestbook_entries to authenticated;
grant select on public.guestbook_entries to anon;
grant select on public.moderators to authenticated;
grant select on public.posts, public.replies, public.testimonies, public.profiles to anon;

drop policy if exists guestbook_select on public.guestbook_entries;
create policy guestbook_select on public.guestbook_entries
  for select to anon, authenticated
  using (
    private.is_moderator()
    or author_id = auth.uid()
    or (moderation_status = 'visible' and (auth.uid() is null or not private.blocked_between(auth.uid(), author_id)))
  );

drop policy if exists guestbook_insert on public.guestbook_entries;
create policy guestbook_insert on public.guestbook_entries
  for insert to authenticated
  with check (author_id = auth.uid() and moderation_status = 'visible' and private.can_contribute());

drop policy if exists guestbook_update on public.guestbook_entries;
create policy guestbook_update on public.guestbook_entries
  for update to authenticated
  using (author_id = auth.uid() or private.is_moderator())
  with check (author_id = auth.uid() or private.is_moderator());

drop policy if exists guestbook_delete on public.guestbook_entries;
create policy guestbook_delete on public.guestbook_entries
  for delete to authenticated
  using (author_id = auth.uid() or private.is_moderator());

drop policy if exists moderators_select on public.moderators;
create policy moderators_select on public.moderators
  for select to authenticated
  using (user_id = auth.uid() or private.is_moderator());

drop policy if exists posts_select on public.posts;
create policy posts_select on public.posts
  for select to anon, authenticated
  using (
    private.is_moderator() or author_id = auth.uid()
    or (moderation_status = 'visible' and (auth.uid() is null or not private.blocked_between(auth.uid(), author_id)))
  );

drop policy if exists replies_select on public.replies;
create policy replies_select on public.replies
  for select to anon, authenticated
  using (
    private.is_moderator() or author_id = auth.uid()
    or (moderation_status = 'visible' and (auth.uid() is null or not private.blocked_between(auth.uid(), author_id)))
  );

drop policy if exists testimonies_select on public.testimonies;
create policy testimonies_select on public.testimonies
  for select to anon, authenticated
  using (
    private.is_moderator() or author_id = auth.uid()
    or (moderation_status = 'visible' and (auth.uid() is null or not private.blocked_between(auth.uid(), author_id)))
  );

drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles
  for select to anon, authenticated
  using (true);

notify pgrst, 'reload schema';
