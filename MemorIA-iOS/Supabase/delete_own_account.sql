-- Memor'ia iOS — suppression du compte depuis l'app (exigence App Store).
-- À exécuter une fois dans le SQL Editor, après supabase/schema.sql.
--
-- Efface l'utilisateur Auth. Les profils, messages, réponses, signalements,
-- blocages et suspensions partent avec lui (cascade).
-- Les proches, souvenirs, livres d'or et témoignages restent sur l'appareil :
-- ils ne sont pas dans ces tables.

create or replace function public.delete_own_account()
returns void
language plpgsql
security definer
set search_path = public, auth
as $$
begin
  if auth.uid() is null then
    raise exception 'Action impossible';
  end if;
  delete from auth.users where id = auth.uid();
end;
$$;

revoke all on function public.delete_own_account() from public, anon;
grant execute on function public.delete_own_account() to authenticated;
