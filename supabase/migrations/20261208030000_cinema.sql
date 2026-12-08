-- Memor'ia — espace Cinéma.
-- À exécuter une fois dans le SQL Editor, après 20261208010000_private_live_verified.sql.
-- Ne pas relancer schema.sql. Ce fichier est répétable et n'efface aucun message existant.
-- Les films insérés ci-dessous sont des publications officielles de leurs ayants droit
-- (Jesus Film, chaîne @jesusfilm ; BibleProject - Français, chaîne @BibleProject-Français).

create table if not exists public.cinema_films (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text,
  youtube_id text not null,
  category text not null default 'jesus',
  language text not null default 'fr',
  position int not null default 0,
  is_published boolean not null default true,
  added_by uuid references auth.users (id) on delete set null default auth.uid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint cinema_films_title_len check (char_length(title) between 1 and 140),
  constraint cinema_films_description_len check (description is null or char_length(description) <= 1000),
  constraint cinema_films_youtube_id_format check (youtube_id ~ '^[A-Za-z0-9_-]{11}$'),
  constraint cinema_films_category_check check (category in ('jesus', 'dieu', 'bible', 'temoignage'))
);

create unique index if not exists cinema_films_youtube_id_key on public.cinema_films (youtube_id);
create index if not exists cinema_films_position_idx on public.cinema_films (is_published, position, created_at);

create or replace function public.touch_cinema_film()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  new.title := regexp_replace(btrim(coalesce(new.title, '')), '\s+', ' ', 'g');
  new.description := nullif(regexp_replace(btrim(coalesce(new.description, '')), '\s+', ' ', 'g'), '');
  new.youtube_id := regexp_replace(btrim(coalesce(new.youtube_id, '')), '\s+', '', 'g');
  new.category := lower(btrim(coalesce(new.category, 'jesus')));
  new.language := lower(nullif(btrim(coalesce(new.language, '')), ''));
  if new.language is null then new.language := 'fr'; end if;
  if char_length(new.title) < 1 or char_length(new.title) > 140 then
    raise exception 'Message invalide';
  end if;
  if new.description is not null and char_length(new.description) > 1000 then
    raise exception 'Message invalide';
  end if;
  if new.youtube_id !~ '^[A-Za-z0-9_-]{11}$' then
    raise exception 'Message invalide';
  end if;
  if new.category not in ('jesus', 'dieu', 'bible', 'temoignage') then
    raise exception 'Message invalide';
  end if;
  if private.contains_banned_term(new.title) or (new.description is not null and private.contains_banned_term(new.description)) then
    raise exception 'Contenu interdit';
  end if;
  if tg_op = 'INSERT' and auth.uid() is not null then
    new.added_by := auth.uid();
  elsif tg_op = 'UPDATE' then
    new.added_by := old.added_by;
    new.created_at := old.created_at;
    new.id := old.id;
  end if;
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists cinema_films_touch on public.cinema_films;
create trigger cinema_films_touch
  before insert or update on public.cinema_films
  for each row execute function public.touch_cinema_film();

alter table public.cinema_films enable row level security;
revoke all on public.cinema_films from public, anon;
grant select on public.cinema_films to anon, authenticated;
grant insert, update, delete on public.cinema_films to authenticated;

drop policy if exists cinema_films_public_select on public.cinema_films;
create policy cinema_films_public_select on public.cinema_films
  for select to anon, authenticated
  using (is_published);

drop policy if exists cinema_films_admin_select on public.cinema_films;
create policy cinema_films_admin_select on public.cinema_films
  for select to authenticated
  using (private.is_admin());

drop policy if exists cinema_films_admin_insert on public.cinema_films;
create policy cinema_films_admin_insert on public.cinema_films
  for insert to authenticated
  with check (private.is_admin());

drop policy if exists cinema_films_admin_update on public.cinema_films;
create policy cinema_films_admin_update on public.cinema_films
  for update to authenticated
  using (private.is_admin())
  with check (private.is_admin());

drop policy if exists cinema_films_admin_delete on public.cinema_films;
create policy cinema_films_admin_delete on public.cinema_films
  for delete to authenticated
  using (private.is_admin());

insert into public.cinema_films (title, description, youtube_id, category, language, position, is_published)
values
  (
    'Le film sur Jésus',
    $d$Film officiel complet JÉSUS, publié par Jesus Film Project. L'histoire de Jésus selon l'Évangile de Luc.$d$,
    'FReVxyoucNU', 'jesus', 'fr', 0, true
  ),
  (
    'Les Évangiles',
    $d$Animation officielle de BibleProject en français : les quatre récits de la vie de Jésus.$d$,
    'L0-8nUbfW5w', 'jesus', 'fr', 1, true
  ),
  (
    'Matthieu 1-13',
    $d$Panorama officiel de BibleProject en français sur la première moitié de l'Évangile selon Matthieu.$d$,
    'wOJY7gRBkNU', 'jesus', 'fr', 2, true
  ),
  (
    'Dieu',
    $d$Animation officielle de BibleProject en français sur l'identité de Dieu dans le récit biblique.$d$,
    'tPxYu0ZPsjs', 'dieu', 'fr', 3, true
  ),
  (
    'Le caractère de Dieu',
    $d$Animation officielle de BibleProject en français, à partir du portrait de Dieu en Exode 34.$d$,
    'r4A91QVsUlI', 'dieu', 'fr', 4, true
  ),
  (
    'La Bible, qu''est-ce que c''est ?',
    $d$Animation officielle de BibleProject en français : la Bible comme une seule histoire qui mène à Jésus.$d$,
    'pYYIYRhlVoI', 'bible', 'fr', 5, true
  )
on conflict (youtube_id) do nothing;

notify pgrst, 'reload schema';
