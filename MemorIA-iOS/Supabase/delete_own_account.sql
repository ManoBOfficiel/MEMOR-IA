-- Contrat appelé par l'app iOS :
--   POST /rest/v1/rpc/delete_own_account
--   { "mode": "anonymize" }  -- choix par défaut
--   { "mode": "delete" }
--
-- anonymize : les messages restent sans date de fin, le nom affiché devient
-- « Membre parti », puis le compte Auth est retiré.
-- delete : les posts, replies et testimonies_shared de la personne passent
-- en status = 'removed' (ils ne sont pas détruits), puis le compte est retiré.
--
-- Les proches, souvenirs et témoignages locaux ne sont pas dans ces tables.
-- Les clés étrangères author_id ne doivent pas effacer les lignes en cascade
-- si l'on veut que « Membre parti » conserve les messages. Préférer
-- ON DELETE SET NULL, ou ne pas supprimer le profil tant que des messages y sont liés.
-- À exécuter après le schéma qui crée posts, replies, testimonies_shared,
-- reports, blocks et moderators.

create or replace function public.delete_own_account(mode text default 'anonymize')
returns void
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'Action impossible';
  end if;

  update public.profiles
    set display_name = 'Membre parti'
    where id = uid;

  if mode = 'delete' then
    begin
      update public.posts set status = 'removed' where author_id = uid;
    exception when undefined_table or undefined_column then
      null;
    end;
    begin
      update public.replies set status = 'removed' where author_id = uid;
    exception when undefined_table or undefined_column then
      null;
    end;
    begin
      update public.testimonies_shared set status = 'removed' where author_id = uid;
    exception when undefined_table or undefined_column then
      null;
    end;
  end if;

  delete from auth.users where id = uid;
end;
$$;

revoke all on function public.delete_own_account(text) from public, anon;
grant execute on function public.delete_own_account(text) to authenticated;
