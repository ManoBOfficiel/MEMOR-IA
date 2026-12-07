-- Nomme le compte de Mano modérateur et administrateur.
-- 1. Crée d'abord le compte dans Memor'ia (e-mail + mot de passe ou lien magique).
-- 2. Remplace l'adresse ci-dessous par CET e-mail, exactement.
-- 3. Exécute ce fichier dans le SQL Editor.
-- Ne mets jamais ici de clé secrète. L'e-mail n'est pas un secret, mais
-- c'est le tien : ne le commite pas si tu modifies ce fichier.

insert into public.moderators (user_id, email, is_admin)
select u.id, u.email, true
from auth.users u
where lower(u.email) = lower('REMPLACER_PAR_TON_EMAIL')
on conflict (user_id) do update
set email = excluded.email,
    is_admin = true;
