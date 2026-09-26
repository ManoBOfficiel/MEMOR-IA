# Memor'ia PWA

Cette version est une application web installable. Elle fonctionne sans App Store et peut être ajoutée à l'écran d'accueil depuis Safari ou Chrome.

## Tester sur l'ordinateur

Depuis ce dossier, lance un serveur HTTPS ou local :

```bash
python3 -m http.server 8080
```

Puis ouvre `http://localhost:8080`.

## Mettre en ligne

Dépose le contenu de ce dossier sur un hébergeur statique comme GitHub Pages, Netlify, Vercel ou Cloudflare Pages. Le site doit être servi en HTTPS pour que le microphone et l'installation PWA fonctionnent correctement.

## Installer sur iPhone

Dans Safari : ouvrir le site → Partager → Ajouter à l'écran d'accueil.

Cette version utilise encore le stockage local du navigateur. Pour un Forum mondial avec vrais comptes et messages synchronisés, il faudra ensuite connecter une base de données et une modération côté serveur.
