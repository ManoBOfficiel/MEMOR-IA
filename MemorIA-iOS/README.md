# Memor'ia pour iPhone

Application native iOS, en Swift et SwiftUI. Ce n'est pas une page web affichée dans une coquille : les proches, les souvenirs, le livre d'or et les témoignages sont enregistrés sur l'appareil avec SwiftData. Le forum, le compte et IA MEMORIA parlent au même projet Supabase que le site, et seulement si tu l'as renseigné.

Le site à la racine du dépôt n'est pas modifié. Tant que `MemorIA/Supabase.plist` est vide, l'app s'ouvre quand même : ces trois écrans disent que la partie en ligne arrive bientôt.

Il faut **Xcode 16** ou plus récent, sur un Mac, avec le SDK iOS 17. L'identifiant prévu est `com.manobofficiel.memoria`. L'équipe de signature n'est pas remplie : c'est à toi de la choisir, avec ton compte Apple Developer.

## Ouvrir le projet

1. Sur le Mac, ouvre le dossier `MemorIA-iOS`.
2. Double-clique sur `MemorIA.xcodeproj` (pas sur un fichier `.swift`).
3. Si Xcode propose de mettre à jour les réglages du projet, tu peux accepter.

## Choisir l'équipe et lancer

1. Dans le navigateur de projet, clique sur la cible **MemorIA**.
2. Onglet **Signing & Capabilities**.
3. Coche **Automatically manage signing**.
4. Dans **Team**, choisis ton équipe (le compte Apple Developer).
5. Le bundle identifier est `com.manobofficiel.memoria`. S'il est déjà pris par une autre app de ton compte, change-le ici, une seule fois, et garde la même valeur pour les essais et pour l'App Store.
6. En haut, choisis un simulateur iPhone, ou ton iPhone branché (sur l'iPhone : Réglages, Confidentialité et sécurité, Mode développeur, si iOS le demande).
7. Appuie sur Run (le triangle).

La première fois, Xcode crée le profil de signature. Sans équipe sélectionnée, la compilation s'arrête sur la signature : ce n'est pas un oubli du code.

Pour une archive App Store : menu **Product**, **Archive**, puis l'Organizer. Le compte Apple Developer payant est nécessaire pour envoyer l'archive. Dans App Store Connect, la fiche de confidentialité doit dire que l'e-mail, le nom affiché, l'identifiant de compte et les textes du forum ou du chat partent vers ton serveur quand la personne a un compte. Les photos, les audios, les souvenirs et les témoignages restent sur l'appareil.

## Ce que l'app fait sans serveur

- Accueil : phrase d'accueil, proches, extraits du livre d'or.
- Proches : ajouter, modifier, supprimer (avec confirmation). Nom, lien, dates facultatives, photo.
- Souvenirs : texte, date facultative, jusqu'à 4 photos.
- Livre d'or pour chaque proche.
- Témoignages : « EVP et TCI », « Voyages astraux », « Témoignages de foi », « Signes reçus ». Titre, texte, date facultative, lien facultatif vers un proche, photo facultative, audio facultatif (micro ou fichier). Le texte d'introduction rappelle qu'il s'agit d'expériences et de croyances, sans promesse de contact et sans publicité pour un médium ou un service payant.
- Les numéros **3114** et **112** sont sur l'écran IA MEMORIA et dans Compte, section Réglages. Un appui propose l'appel.

Les photos sont réduites (côté long 1600 px, JPEG). Un fichier de plus de 20 Mo est refusé. L'audio importé est limité à 25 Mo. L'enregistrement au micro s'arrête au bout de 10 minutes.

## Brancher Supabase

Le schéma est celui du dossier `supabase/` à la racine (`schema.sql`, fonction `memoria-chat`). Ne mets jamais la clé `service_role`, une clé `sb_secret_…`, ni la clé du modèle d'IA dans l'app. La clé d'IA reste un secret de la fonction, comme pour le site.

1. Crée le projet Supabase et exécute `supabase/schema.sql`, comme dans `supabase/README.md`.
2. Dans Xcode, ouvre `MemorIA/Supabase.plist`.
3. Colle l'URL du projet (`https://xxxx.supabase.co`) dans `SUPABASE_URL`.
4. Colle la clé **anon public** (ou `sb_publishable_…`) dans `SUPABASE_ANON_KEY`.
5. Relance l'app. Les écrans Forum, Compte et IA MEMORIA s'ouvrent. Si la clé est secrète ou incomplète, l'app le dit et refuse de s'en servir.

Authentification, dans le tableau Supabase :

- **Authentication > Providers > Email** activé. Mot de passe d'au moins 8 caractères.
- **Authentication > URL Configuration > Redirect URLs**, ajoute `memoria://auth-callback` pour le lien magique. Le lien ouvre l'app grâce au scheme `memoria`.

Les messages publiés (forum, réponses, témoignages partagés) sont prévus pour rester sans date de fin. Rien n'est effacé automatiquement, ni sur l'iPhone ni par une durée. Seule la personne qui a écrit, ou un modérateur, peut les retirer. Le statut est `visible`, `hidden` ou `removed` dans les tables `posts`, `replies` et `testimonies_shared`. Les modérateurs sont les lignes de la table `moderators`.

Pour que le bouton **Supprimer mon compte** aboutisse, exécute une fois `Supabase/delete_own_account.sql` de ce dossier après le schéma du serveur. L'app propose deux choix, le premier par défaut : garder les messages sous le nom « Membre parti », ou les passer en `removed`. Les souvenirs sur l'iPhone ne sont pas touchés.

IA MEMORIA appelle la fonction déjà prévue, `memoria-chat`. Le déploiement et le secret `AI_API_KEY` sont décrits dans `supabase/README.md`. Sans cette clé, l'écran dit que l'IA arrive bientôt. Un message de détresse aiguë reçoit le 3114 et le 112, sur l'appareil, même si la fonction ne répond pas.

Pour nommer un modérateur, ajoute son identifiant dans la table `moderators` (`user_id`). Ce compte voit les signalements et peut masquer, retirer ou rétablir un message ou un témoignage partagé. Rien n'est purgé par le temps.

## À vérifier dans Xcode

Sans rien écrire dans `Supabase.plist` :

- L'app s'ouvre sur l'accueil, en français, fond brun clair `#e8d2b8`, boutons `#8b542d`.
- Ajouter un proche avec une photo, un souvenir avec plusieurs photos, un hommage. Tout est encore là après avoir quitté l'app.
- Supprimer : la confirmation s'affiche, Annuler ne retire rien.
- Un témoignage avec enregistrement (le système demande le micro) ou un fichier audio, puis lecture.
- Forum, Compte et IA affichent « bientôt ». Les numéros 3114 et 112 sont visibles et proposent l'appel (sur le simulateur, l'appel téléphonique ne part pas : c'est normal).

Avec Supabase renseigné :

- Créer un compte, accepter les règles (elles disent que les messages restent sans limite), publier, répondre, signaler et bloquer sur chaque message. Partager un témoignage : signaler et bloquer aussi.
- Un message qui contient un mot refusé, par exemple « haineux », est refusé avant l'envoi. Aucun message local n'est effacé tout seul, y compris la conversation avec IA MEMORIA.
- Un compte dans `moderators` voit Modération : masquer, retirer, rétablir.
- Supprimer le compte : le premier choix garde les messages sous « Membre parti ». Le second les passe en `removed`.
- IA MEMORIA : une phrase ordinaire reçoit une réponse une fois la fonction déployée avec sa clé. « Je veux mourir » affiche le texte avec le 3114 et le 112.

Le dossier `Tools/` rejoue les mêmes contrôles de mots et de configuration que le site. Il ne fait pas partie de l'app.
