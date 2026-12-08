-- Memor'ia — messages privés, directs, badge vérifié.
-- À exécuter une fois dans le SQL Editor, après les migrations déjà en place.
-- Ne pas relancer schema.sql. Ce fichier est répétable et n'efface aucun message existant.

alter table public.profiles add column if not exists is_verified boolean not null default false;

create or replace function private.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.moderators
    where user_id = auth.uid() and is_admin
  );
$$;

revoke all on function private.is_admin() from public, anon;
grant execute on function private.is_admin() to authenticated;

create or replace function public.protect_profile()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'UPDATE' then
    new.id := old.id;
    if not (
      auth.uid() is null
      or private.is_admin()
      or coalesce(current_setting('memoria.verify', true), '') = 'on'
      or coalesce(current_setting('memoria.account_deletion', true), '') = 'on'
    ) then
      new.is_verified := old.is_verified;
    end if;
  elsif auth.uid() is not null and not private.is_admin() then
    new.is_verified := false;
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

update public.profiles
set is_verified = true
where id = '069d1fb9-8a34-4237-a14f-ae1a44d1af45';

create table if not exists public.private_messages (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references public.profiles (id) on delete cascade,
  recipient_id uuid references public.profiles (id) on delete set null,
  parent_id uuid references public.private_messages (id) on delete cascade,
  kind text not null check (kind in ('proposal', 'reply')),
  category text,
  subject text,
  body text not null,
  created_at timestamptz not null default now(),
  read_at timestamptz,
  moderation_status text not null default 'visible' check (moderation_status in ('visible', 'hidden', 'removed')),
  removed_by uuid references public.profiles (id) on delete set null,
  removed_at timestamptz,
  removal_reason text
);

create index if not exists private_messages_sender_idx on public.private_messages (sender_id, created_at desc);
create index if not exists private_messages_recipient_idx on public.private_messages (recipient_id, created_at desc);
create index if not exists private_messages_parent_idx on public.private_messages (parent_id);

create or replace function public.prepare_private_message()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  new.body := btrim(coalesce(new.body, ''));
  new.subject := nullif(regexp_replace(btrim(coalesce(new.subject, '')), '\s+', ' ', 'g'), '');
  new.category := nullif(regexp_replace(btrim(coalesce(new.category, '')), '\s+', ' ', 'g'), '');
  if char_length(new.body) < 1 or char_length(new.body) > 4000 then
    raise exception 'Message invalide';
  end if;
  if new.subject is not null and char_length(new.subject) > 140 then
    raise exception 'Message invalide';
  end if;
  if private.contains_banned_term(new.body) or (new.subject is not null and private.contains_banned_term(new.subject)) then
    raise exception 'Contenu interdit';
  end if;
  if tg_op = 'INSERT' then
    if auth.uid() is not null then new.sender_id := auth.uid(); end if;
    new.moderation_status := 'visible';
    new.removed_by := null;
    new.removed_at := null;
    new.removal_reason := null;
    new.read_at := null;
    if new.kind = 'proposal' then
      new.recipient_id := null;
      new.parent_id := null;
    elsif new.kind = 'reply' then
      if new.parent_id is null then raise exception 'Action impossible'; end if;
    else
      raise exception 'Action impossible';
    end if;
  elsif auth.uid() is not null then
    new.sender_id := old.sender_id;
    new.recipient_id := old.recipient_id;
    new.parent_id := old.parent_id;
    new.kind := old.kind;
    new.category := old.category;
    new.subject := old.subject;
    new.body := old.body;
    new.created_at := old.created_at;
    if private.is_admin() or private.is_moderator() then
      if new.moderation_status in ('hidden', 'removed') and new.moderation_status is distinct from old.moderation_status then
        new.removed_by := auth.uid();
        new.removed_at := now();
        if new.removal_reason is null or btrim(new.removal_reason) = '' then
          new.removal_reason := 'Retiré par la modération';
        end if;
      elsif new.moderation_status = 'visible' then
        new.removed_by := null;
        new.removed_at := null;
        new.removal_reason := null;
      end if;
    elsif auth.uid() = old.sender_id and new.moderation_status = 'removed' then
      new.removed_by := auth.uid();
      new.removed_at := now();
      new.removal_reason := 'Suppression par l’auteur';
    else
      new.moderation_status := old.moderation_status;
      new.removed_by := old.removed_by;
      new.removed_at := old.removed_at;
      new.removal_reason := old.removal_reason;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists private_messages_prepare on public.private_messages;
create trigger private_messages_prepare
  before insert or update on public.private_messages
  for each row execute function public.prepare_private_message();

alter table public.private_messages enable row level security;
revoke all on public.private_messages from public, anon;
grant select, insert, update on public.private_messages to authenticated;

drop policy if exists private_messages_select on public.private_messages;
create policy private_messages_select on public.private_messages
  for select to authenticated
  using (
    sender_id = auth.uid()
    or recipient_id = auth.uid()
    or private.is_admin()
  );

drop policy if exists private_messages_insert_proposal on public.private_messages;
create policy private_messages_insert_proposal on public.private_messages
  for insert to authenticated
  with check (
    sender_id = auth.uid()
    and kind = 'proposal'
    and recipient_id is null
    and parent_id is null
    and moderation_status = 'visible'
    and private.can_contribute()
  );

drop policy if exists private_messages_insert_reply on public.private_messages;
create policy private_messages_insert_reply on public.private_messages
  for insert to authenticated
  with check (
    sender_id = auth.uid()
    and kind = 'reply'
    and parent_id is not null
    and recipient_id is not null
    and moderation_status = 'visible'
    and private.is_admin()
  );

drop policy if exists private_messages_update on public.private_messages;
create policy private_messages_update on public.private_messages
  for update to authenticated
  using (sender_id = auth.uid() or recipient_id = auth.uid() or private.is_admin())
  with check (sender_id = auth.uid() or recipient_id = auth.uid() or private.is_admin());

create table if not exists public.live_sessions (
  id uuid primary key default gen_random_uuid(),
  host_id uuid not null references public.profiles (id) on delete cascade,
  title text not null,
  youtube_id text not null,
  status text not null default 'scheduled' check (status in ('scheduled', 'live', 'ended')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  started_at timestamptz,
  ended_at timestamptz
);

create index if not exists live_sessions_created_idx on public.live_sessions (created_at desc);

create or replace function public.prepare_live_session()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  new.title := regexp_replace(btrim(coalesce(new.title, '')), '\s+', ' ', 'g');
  new.youtube_id := regexp_replace(btrim(coalesce(new.youtube_id, '')), '\s+', '', 'g');
  if char_length(new.title) < 2 or char_length(new.title) > 140 then
    raise exception 'Message invalide';
  end if;
  if new.youtube_id !~ '^[A-Za-z0-9_-]{11}$' then
    raise exception 'Message invalide';
  end if;
  if private.contains_banned_term(new.title) then
    raise exception 'Contenu interdit';
  end if;
  if tg_op = 'INSERT' and auth.uid() is not null then
    new.host_id := auth.uid();
  elsif tg_op = 'UPDATE' then
    new.host_id := old.host_id;
    new.created_at := old.created_at;
  end if;
  if new.status = 'live' and new.started_at is null then
    new.started_at := now();
  end if;
  if new.status = 'ended' and new.ended_at is null then
    new.ended_at := now();
  end if;
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists live_sessions_prepare on public.live_sessions;
create trigger live_sessions_prepare
  before insert or update on public.live_sessions
  for each row execute function public.prepare_live_session();

alter table public.live_sessions enable row level security;
revoke all on public.live_sessions from public, anon;
grant select on public.live_sessions to anon, authenticated;
grant insert, update on public.live_sessions to authenticated;

drop policy if exists live_sessions_select on public.live_sessions;
create policy live_sessions_select on public.live_sessions
  for select to anon, authenticated
  using (true);

drop policy if exists live_sessions_write on public.live_sessions;
create policy live_sessions_write on public.live_sessions
  for insert to authenticated
  with check (host_id = auth.uid() and private.is_admin());

drop policy if exists live_sessions_update on public.live_sessions;
create policy live_sessions_update on public.live_sessions
  for update to authenticated
  using (private.is_admin())
  with check (private.is_admin());

create table if not exists public.live_reactions (
  id uuid primary key default gen_random_uuid(),
  live_id uuid not null references public.live_sessions (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null check (kind in ('heart', 'like')),
  created_at timestamptz not null default now()
);

create index if not exists live_reactions_live_idx on public.live_reactions (live_id, kind);
create unique index if not exists live_reactions_one_like_idx
  on public.live_reactions (live_id, user_id)
  where kind = 'like';

alter table public.live_reactions enable row level security;
revoke all on public.live_reactions from public, anon;
grant select on public.live_reactions to anon, authenticated;
grant insert, delete on public.live_reactions to authenticated;

drop policy if exists live_reactions_select on public.live_reactions;
create policy live_reactions_select on public.live_reactions
  for select to anon, authenticated
  using (true);

drop policy if exists live_reactions_insert on public.live_reactions;
create policy live_reactions_insert on public.live_reactions
  for insert to authenticated
  with check (user_id = auth.uid() and private.can_contribute());

drop policy if exists live_reactions_delete_like on public.live_reactions;
create policy live_reactions_delete_like on public.live_reactions
  for delete to authenticated
  using (user_id = auth.uid() and kind = 'like');

create table if not exists public.live_comments (
  id uuid primary key default gen_random_uuid(),
  live_id uuid not null references public.live_sessions (id) on delete cascade,
  author_id uuid not null references public.profiles (id) on delete cascade,
  body text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  moderation_status text not null default 'visible' check (moderation_status in ('visible', 'hidden', 'removed')),
  removed_by uuid references public.profiles (id) on delete set null,
  removed_at timestamptz,
  removal_reason text
);

create index if not exists live_comments_live_idx on public.live_comments (live_id, created_at);

create or replace function public.prepare_live_comment()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    new.body := btrim(coalesce(new.body, ''));
    if char_length(new.body) < 1 or char_length(new.body) > 1000 then
      raise exception 'Message invalide';
    end if;
    if private.contains_banned_term(new.body) then
      raise exception 'Contenu interdit';
    end if;
    if auth.uid() is not null then new.author_id := auth.uid(); end if;
    new.moderation_status := 'visible';
    new.removed_by := null;
    new.removed_at := null;
    new.removal_reason := null;
  elsif auth.uid() is not null then
    new.live_id := old.live_id;
    new.author_id := old.author_id;
    new.body := old.body;
    new.created_at := old.created_at;
    if private.is_moderator() then
      if new.moderation_status in ('hidden', 'removed') and new.moderation_status is distinct from old.moderation_status then
        new.removed_by := auth.uid();
        new.removed_at := now();
        if new.removal_reason is null or btrim(new.removal_reason) = '' then
          new.removal_reason := 'Retiré par la modération';
        end if;
      elsif new.moderation_status = 'visible' then
        new.removed_by := null;
        new.removed_at := null;
        new.removal_reason := null;
      end if;
    elsif auth.uid() = old.author_id and new.moderation_status = 'removed' then
      new.removed_by := auth.uid();
      new.removed_at := now();
      new.removal_reason := 'Suppression par l’auteur';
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

drop trigger if exists live_comments_prepare on public.live_comments;
create trigger live_comments_prepare
  before insert or update on public.live_comments
  for each row execute function public.prepare_live_comment();

alter table public.live_comments enable row level security;
revoke all on public.live_comments from public, anon;
grant select on public.live_comments to anon, authenticated;
grant insert, update on public.live_comments to authenticated;

drop policy if exists live_comments_select on public.live_comments;
create policy live_comments_select on public.live_comments
  for select to anon, authenticated
  using (
    private.is_moderator()
    or author_id = auth.uid()
    or (
      moderation_status = 'visible'
      and (auth.uid() is null or not private.blocked_between(auth.uid(), author_id))
    )
  );

drop policy if exists live_comments_insert on public.live_comments;
create policy live_comments_insert on public.live_comments
  for insert to authenticated
  with check (author_id = auth.uid() and moderation_status = 'visible' and private.can_contribute());

drop policy if exists live_comments_update on public.live_comments;
create policy live_comments_update on public.live_comments
  for update to authenticated
  using (author_id = auth.uid() or private.is_moderator())
  with check (author_id = auth.uid() or private.is_moderator());

alter table public.live_reactions replica identity full;
alter table public.live_comments replica identity full;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'live_reactions'
  ) then
    alter publication supabase_realtime add table public.live_reactions;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'live_comments'
  ) then
    alter publication supabase_realtime add table public.live_comments;
  end if;
end $$;

alter table public.reports drop constraint if exists reports_target_type_check;
alter table public.reports add constraint reports_target_type_check
  check (target_type in ('post', 'reply', 'user', 'testimony', 'guestbook', 'live_comment'));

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
  elsif new.target_type = 'live_comment' then
    if not exists (select 1 from public.live_comments where id = new.target_id) then raise exception 'Contenu introuvable'; end if;
    if exists (select 1 from public.live_comments where id = new.target_id and author_id = auth.uid()) then raise exception 'Action impossible'; end if;
  elsif new.target_type = 'user' then
    if not exists (select 1 from public.profiles where id = new.target_id) then raise exception 'Contenu introuvable'; end if;
    if new.target_id = auth.uid() then raise exception 'Action impossible'; end if;
  else
    raise exception 'Action impossible';
  end if;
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
    delete from public.live_reactions where user_id = uid;
    delete from public.live_comments where author_id = uid;
    delete from public.private_messages where sender_id = uid or recipient_id = uid;
    delete from public.reports where reporter_id = uid;
    delete from public.blocks where blocker_id = uid or blocked_id = uid;
    delete from public.suspensions where user_id = uid or suspended_by = uid;
    delete from public.profiles where id = uid;
  else
    update public.profiles
      set role = 'member', display_name = 'Membre parti', is_verified = false, anonymized_at = now(), terms_accepted_at = null
      where id = uid;
  end if;
  delete from auth.users where id = uid;
end;
$$;

notify pgrst, 'reload schema';
