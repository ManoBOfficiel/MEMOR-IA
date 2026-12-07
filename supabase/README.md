# Supabase pour Memor'ia

Ce dossier prépare le forum, les comptes et IA MEMORIA. Le projet Supabase n'existe pas encore : tant que `config.js` à la racine est vide, l'application le dit et les souvenirs locaux continuent de fonctionner.

Le guide complet est aussi dans le README à la racine. Les commandes ci-dessous suffisent pour brancher le serveur.

## 1. Créer le projet

Sur [supabase.com](https://supabase.com), créer un projet et noter la référence (Project ref), l'URL et la clé **anon public**.

## 2. Créer les tables et la sécurité

Dans **SQL Editor**, coller et exécuter `schema.sql` en entier.

Le script :

- crée `profiles`, `posts`, `replies`, `reports`, `blocks`, `suspensions` ;
- active la sécurité par ligne (RLS) et ne donne rien au rôle anonyme ;
- exige l'acceptation des règles (version `2026-12`) avant d'écrire ;
- refuse les mots listés dans `safety.js`, après avoir retiré les accents ;
- passe un message signalé en `flagged`, donc hors du fil public, en attendant une relecture ;
- empêche un membre de s'attribuer le rôle `moderator` (seul le SQL Editor, où `auth.uid()` est vide, peut le faire).

Pour recommencer pendant un essai, et seulement dans ce cas :

```sql
drop table if exists public.reports, public.blocks, public.suspensions, public.replies, public.posts, public.profiles cascade;
```

Puis relancer `schema.sql`.

## 3. Auth

**Authentication > Providers > Email** : activé.

**Authentication > URL Configuration** :

- Site URL : `https://manobofficiel.github.io/MEMOR-IA/`
- Redirect URLs :
  - `https://manobofficiel.github.io/MEMOR-IA/`
  - `https://manobofficiel.github.io/MEMOR-IA/index.html`
  - `http://localhost:8080/`
  - `http://127.0.0.1:8080/`

## 4. Clé publique dans l'application

Dans `config.js`, à la racine du site :

```js
export const MEMORIA_CONFIG = {
  supabaseUrl: "https://xxxx.supabase.co",
  supabaseAnonKey: "cle-anon-ou-sb_publishable"
};
```

La clé anon est publique par conception. Ne pas y mettre `service_role`, `sb_secret_…`, ni `AI_API_KEY`.

## 5. Modération

```sql
update public.profiles
set role = 'moderator'
where id = 'uuid-du-compte';
```

Relire ensuite :

```sql
select created_at, target_type, target_id, reason from public.reports order by created_at desc;
update public.posts set moderation_status = 'hidden' where id = 'uuid-du-message';
insert into public.suspensions (user_id, suspended_by, reason)
values ('uuid-du-membre', 'uuid-du-moderateur', 'à préciser');
```

L'application permet aussi ces actions au modérateur connecté.

## 6. Conservation et modération

Après `schema.sql`, exécute `migrations/20261207120000_permanent_moderation.sql`.

Ce script :

- garde les messages, réponses, témoignages et hommages partagés sans expiration ;
- remplace le statut `flagged` par `visible`, `hidden` ou `removed`, avec `removed_by`, `removed_at` et `removal_reason` ;
- crée la table `moderators` ;
- laisse un signalement en file, sans retirer le message ;
- ajoute `delete_my_account` : `anonymize` (défaut, nom « Membre parti ») ou `delete_messages`.

Puis crée ton compte dans l'application et exécute `seed.moderator.sql` après avoir remplacé `REMPLACER_PAR_TON_EMAIL`.

## 7. Témoignages partagés

Relancer `schema.sql` si le projet existe déjà. Le script ajoute :

- les tables `testimonies` et `testimony_reactions`, avec les mêmes règles de ligne que le forum ;
- le signalement d'un témoignage (`target_type = 'testimony'`) ;
- le bucket privé `testimony-audio` (8 Mo, audio seulement), lisible par les membres quand le récit est visible.

Les catégories sont `evp`, `astral`, `faith` et `signs`. Un récit local n'est pas copié tout seul : la personne choisit « Partager ». Le prénom d'un proche peut apparaître ; le dossier privé du proche, non.

Les mots de voyance, de médium et de service payant sont refusés, comme les insultes déjà en place. L'application rappelle qu'elle n'établit pas de contact avec une personne disparue.

## 8. IA MEMORIA

La fonction est dans `functions/memoria-chat`. Elle refuse les appels sans membre connecté. `verify_jwt` est à `false` dans `config.toml` pour que le prévol CORS du navigateur passe ; le contrôle du jeton est fait dans la fonction.

```bash
supabase login
supabase link --project-ref REMPLACER_PAR_LA_REFERENCE
supabase secrets set AI_API_KEY=sk-remplacer
supabase secrets set AI_MODEL=gpt-4o-mini
# supabase secrets set AI_API_URL=https://api.openai.com/v1/chat/completions
supabase functions deploy memoria-chat
```

`AI_API_URL` est facultatif. Par défaut, la fonction appelle `https://api.openai.com/v1/chat/completions` avec `max_tokens`. Le endpoint doit parler ce format.

Ne pas journaliser le corps des requêtes. Un message de détresse aiguë (« je veux mourir », « je vais me suicider », etc.) reçoit le 3114 et le 112 sans être envoyé au modèle. Une évocation du suicide d'un proche, elle, peut être envoyée au modèle : la consigne lui demande d'écouter d'abord, et d'indiquer les numéros si la personne parle de sa propre détresse.
