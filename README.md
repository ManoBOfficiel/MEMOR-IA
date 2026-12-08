# Memor'ia

Application web installable, en français, pour garder une place aux personnes qu'on aime. Elle fonctionne sans App Store : on l'ouvre dans Safari ou Chrome, puis on l'ajoute à l'écran d'accueil.

Le site reste statique. GitHub Pages sert les fichiers à la racine, sans étape de construction.

## Ce qui fonctionne dès maintenant

Tout cela reste sur l'appareil, même sans compte :

- ajouter un proche (nom, lien, dates facultatives, photo) ;
- ouvrir son espace mémoire ;
- ajouter, modifier et supprimer des souvenirs (texte, jusqu'à 4 photos, date facultative) ;
- tenir un livre d'or par proche, visible aussi sur l'accueil ;
- écrire des témoignages (EVP et TCI, voyages astraux, foi, signes reçus), avec une date, un lien vers un proche, une photo et un son facultatifs ;
- réagir par « Merci pour ce partage », modifier, et supprimer seulement après confirmation ;
- demander confirmation avant une suppression ;
- dicter un texte quand le navigateur le permet.

Les photos sont enregistrées dans IndexedDB. Chaque fiche porte un identifiant, des dates de création et de mise à jour, et un état `syncState` (`pending` ou `synced`) pour une future synchronisation. Rien de tout cela n'est envoyé tant qu'aucun serveur n'est branché.

## Ce qui attend Supabase

Sans URL ni clé dans `config.js`, ces écrans le disent clairement, et le reste de l'application continue de marcher :

- **Compte** : « Les comptes arrivent bientôt ».
- **Forum** : « Le forum partagé arrive bientôt ».
- **IA MEMORIA** : « IA MEMORIA arrive bientôt », avec les numéros 3114 et 112.
- **Témoignages** : les récits locaux fonctionnent tout de suite. L'écran dit que le partage avec la communauté viendra plus tard.

Quand Supabase est configuré :

- inscription et connexion par e-mail et mot de passe, ou par lien magique ;
- forum partagé : messages, réponses, signalement, blocage, suspension ;
- acceptation des règles avant de publier ;
- filtre des mots déjà refusés, dans l'application et dans la base ;
- modération : un message signalé passe « en revue » et quitte le fil public ; un modérateur peut le retirer, le rétablir ou suspendre un membre ;
- IA MEMORIA, uniquement à travers la Edge Function `memoria-chat`. La clé du modèle ne va jamais dans le navigateur ;
- témoignages partagés, avec les mêmes règles que le forum (mots refusés, signalement, blocage, acceptation des règles) et un bucket `testimony-audio` pour les sons.

## Tester sur l'ordinateur

Depuis ce dossier :

```bash
python3 -m http.server 8080
```

Puis ouvrir `http://localhost:8080`.

## Mettre en ligne

Le dépôt est servi par GitHub Pages depuis la branche `main`, à la racine : `https://manobofficiel.github.io/MEMOR-IA/`.

Il faut le HTTPS pour le microphone, le lien magique et l'installation. Sur iPhone, dans Safari : Partager, puis Ajouter à l'écran d'accueil.

## Configurer Supabase

Il n'y a pas encore de projet. Les étapes ci-dessous le créent. Le détail technique est aussi dans `supabase/README.md`.

1. Créer un projet sur [supabase.com](https://supabase.com).
2. Ouvrir **SQL Editor**. Coller et exécuter `supabase/schema.sql`. Puis coller et exécuter `supabase/migrations/20261207120000_permanent_moderation.sql`. Si le projet existe déjà, exécute seulement ce fichier de migration : il ne recrée pas les comptes. Il n'y a aucune suppression automatique.
3. Ouvrir **Authentication > Providers** et laisser **Email** activé. Pour le mot de passe, une longueur minimale de 8 caractères correspond à l'application. La confirmation par e-mail peut rester activée : l'application le dit alors à la personne.
4. Ouvrir **Authentication > URL Configuration**.
   - **Site URL** : `https://manobofficiel.github.io/MEMOR-IA/`
   - **Redirect URLs**, une par ligne :
     - `https://manobofficiel.github.io/MEMOR-IA/`
     - `https://manobofficiel.github.io/MEMOR-IA/index.html`
     - `http://localhost:8080/`
     - `http://127.0.0.1:8080/`
5. Dans **Project Settings > API**, copier **Project URL** et la clé **anon public** (ou la clé publishable `sb_publishable_…`).
6. Les coller dans `config.js` :

```js
export const MEMORIA_CONFIG = {
  supabaseUrl: "https://xxxx.supabase.co",
  supabaseAnonKey: "la-cle-anon-publique"
};
```

7. Ne jamais y mettre la clé `service_role`, une clé `sb_secret_…`, ni la clé du modèle d'IA. L'application refuse une clé secrète et le dit à l'écran.
8. Redéployer le site. Le service worker est en `memoria-pwa-v9` et recharge les fichiers dès que la connexion est là.

9. Créer ton compte dans l'application, avec l'e-mail que tu veux utiliser pour modérer.
10. Ouvrir `supabase/seed.moderator.sql`, remplacer `REMPLACER_PAR_TON_EMAIL` par cet e-mail, puis exécuter le fichier dans le SQL Editor. Ça t'inscrit dans la table `moderators` comme administrateur. Ne mets aucune clé secrète dans ce fichier.
11. Recharger Memor'ia. L'onglet Compte affiche **Espace modération** : signalements, contenus masqués ou retirés, bannissement.
12. Pour les messages privés, le direct et le badge vérifié, exécuter **une fois** `supabase/migrations/20261208010000_private_live_verified.sql` dans le SQL Editor. Ne pas relancer `schema.sql` ni la migration du 7 décembre. Le fichier est répétable. Il ajoute `profiles.is_verified`, les tables `private_messages`, `live_sessions`, `live_reactions`, `live_comments`, et marque le profil `069d1fb9-8a34-4237-a14f-ae1a44d1af45` comme vérifié s'il existe déjà.
13. Pour le cinéma, exécuter **une fois** `supabase/migrations/20261208030000_cinema.sql`. Il crée `cinema_films` et ajoute quelques films officiels (Jesus Film Project et BibleProject - Français). Sans cette étape, l'onglet Cinéma montre déjà la même liste de repli.

## Cinéma et musique

L'onglet **Cinéma** propose des films et des vidéos sur Dieu et Jésus-Christ, avec un mode cinéma (fond noir, lecteur large). Un administrateur peut ajouter, modifier, masquer, supprimer et réordonner les films une fois la migration appliquée.

La musique de fond est **Hallelujah**, chœur du *Messie* (HWV 56) de Georg Friedrich Haendel. Enregistrement du 2 avril 1926 au Royal Albert Hall, Londres, par le Royal Choral Society et le Royal Albert Hall Orchestra, sous la direction de Malcolm Sargent (Electrola EJ 39). Le fichier `assets/audio/handel-hallelujah.m4a` est le même que celui de l'app iOS : AAC, 4 min 00, avec un fondu de boucle. Source : [Wikimedia Commons, Public Domain Project](https://commons.wikimedia.org/wiki/File:PDP-CH_-_Royal_Choral_Society_-_Malcolm_Sargent_-_Messiah_-_Hallelujah_Chorus_-_Electrola-ej39-04871.flac). Licence : domaine public, droits voisins expirés, aucune restriction connue. Ce n'est pas l'Alléluia de Leonard Cohen. Le bouton rond à côté de MBC coupe ou remet cette musique. Elle ne démarre qu'après un geste, reste basse, et se tait pendant un film, un direct ou un enregistrement.

Les messages du forum, les réponses, les témoignages partagés et les hommages partagés restent sans date de fin. Un signalement ne les retire pas tout seul. Toi seul, comme modérateur, peux masquer, retirer (avec une raison notée) ou rétablir. La personne peut aussi supprimer son propre message, ou fermer son compte en gardant les messages sous le nom « Membre parti » (choix proposé) ou en demandant leur effacement.

## Activer IA MEMORIA

La conversation passe par la fonction `supabase/functions/memoria-chat`. Elle vérifie que la personne est connectée, puis appelle un endpoint compatible avec l'API OpenAI. Sans clé, l'écran dit que l'IA arrive bientôt. Si le message exprime une détresse aiguë, la fonction répond avec le 3114 et le 112 sans appeler le modèle.

1. Installer la [CLI Supabase](https://supabase.com/docs/guides/cli).
2. Depuis ce dossier :

```bash
supabase login
supabase link --project-ref REMPLACER_PAR_LA_REFERENCE
supabase secrets set AI_API_KEY=sk-remplacer
supabase secrets set AI_MODEL=gpt-4o-mini
# Facultatif, si le modèle n'est pas chez OpenAI :
# supabase secrets set AI_API_URL=https://api.openai.com/v1/chat/completions
supabase functions deploy memoria-chat
```

3. `AI_API_KEY` reste un secret de la fonction. Elle n'est pas dans `config.js`.
4. `AI_API_URL` doit accepter le format Chat Completions (`messages`, `max_tokens`). `AI_MODEL` est le nom du modèle chez ce fournisseur.
5. Ne pas activer l'enregistrement du corps des requêtes pour cette fonction : les messages de deuil n'ont pas à finir dans les journaux.

L'IA ne prétend pas être la personne disparue ni un thérapeute. Elle encourage le lien avec des humains. Le 3114 (prévention du suicide, 24h/24, gratuit) et le 112 (urgence) sont affichés sur l'écran, et donnés dans la réponse si la détresse est évoquée.

Sur iPhone, si l'application est installée, le lien magique peut s'ouvrir dans Safari plutôt que dans l'icône. Le mot de passe, lui, se saisit dans l'application.

## À vérifier après la mise en ligne

- Ajouter un proche, un souvenir avec photo, un hommage, puis recharger : tout est encore là.
- Modifier, puis supprimer en annulant d'abord la confirmation.
- Forum, Compte et IA affichent « bientôt » tant que `config.js` est vide. L'onglet Témoignages enregistre déjà sur l'appareil, et dit que le partage communautaire viendra ensuite.
- Déposer un témoignage avec une catégorie, un son ou une photo, filtrer, dire « Merci pour ce partage », modifier, annuler une suppression puis confirmer.
- Un récit qui fait de la publicité pour une voyance est refusé. L'écran rappelle que l'application ne promet pas un contact, et le 3114 reste accessible.
- Une fois Supabase branché : créer un compte, accepter les règles, publier, répondre, signaler, bloquer.
- Un message qui contient un mot refusé (par exemple « haineux ») est rejeté par l'application et par la base.
- Avec la clé d'IA : une phrase ordinaire reçoit une réponse ; « je veux mourir » reçoit le 3114 et le 112, sans appel au modèle.
