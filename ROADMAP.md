# Roadmap

Du plus urgent au plus ambitieux. La refonte design system + UI/UX arrive tôt : les vues sont déjà séparées du moteur,
donc on peut refaire l'interface sans attendre le nouveau moteur. Les tailles (S, M, L) donnent un ordre de grandeur
relatif, pas une durée.

## Phase 0 — Finir la version actuelle (S)

- Cache de LoL : à la fermeture d'une app, ne garder que ce qu'elle a lu (premier aperçu du cache intelligent de la
  phase 3).
- Clés R2 dans le trousseau macOS au lieu de `rclone.conf`, avec un bouton « Importer depuis rclone » dans les réglages.
- Bloquer « Déplacer vers le drive » tant que la liste du drive n'est pas chargée, pour éviter d'envoyer deux fois la
  même app.
- « Vérification complète » : si un jeu a une signature invalide parce qu'il modifie sa propre app, se rabattre sur la
  comparaison d'empreintes au lieu d'échouer.
- Mettre le projet sous git en local, avec un `.gitignore` (`build/`, `.DS_Store`, aucun fichier de clés).
- Mettre à jour le README, puis supprimer les apps de test sur R2 et sur le Mac.

## Phase 1 — Nom, dépôt et ouverture du code (M)

**Nom : apps-in-drive.** Retenu parce qu'il parle de stockage, pas d'apps qui tournent dans le cloud.

- Vérifier la cask Homebrew, le domaine (`.app`, `.dev` ou `.com`) et les marques déposées (INPI, EUIPO, USPTO).
- Choisir le nom affiché de l'app (apps-in-drive ou AppDrive) et celui de l'outil en ligne de commande.
- Acheter le domaine.
- Aligner les noms dans le code : outil en ligne de commande, nom de l'app, identifiant (`io.appdrive.*`), service du
  trousseau, README.

**Dépôt GitHub** : [grintzdel/apps-in-drive](https://github.com/grintzdel/apps-in-drive), une issue par point de
cette roadmap.

- Privé pour l'instant, rendu public à la sortie de la 0.2.
- Licence (MIT ou Apache-2.0), guide de contribution, modèles d'issues.
- Tests automatiques sur une machine macOS à chaque modification : les tests du script et les tests Swift, contre un
  drive local.

**Distribution.**

- App signée avec un compte Apple Developer et notarisée, avec publication via Homebrew (`brew install --cask`).
- Note de sécurité : où sont les clés, ce que peut faire quelqu'un qui a accès au bucket, comment l'intégrité des images
  est vérifiée.

**Landing page.**

- Une page sur le nouveau domaine : ce que fait l'app en une phrase, une courte vidéo d'une app lancée depuis le drive,
  la commande `brew install`, le lien vers GitHub, une FAQ (coût de stockage, sécurité, apps compatibles).
- Hébergée sur GitHub Pages ou Vercel, déployée depuis le dépôt.
- Une inscription pour être prévenu des nouvelles versions (facultatif).

## Phase 2 — Design system et refonte UI/UX (L)

**Audit** des problèmes vus en conditions réelles :

- des actions importantes cachées dans le menu « … » ;
- un cache plein qu'on ne comprend pas ;
- un premier lancement de 36 min sans estimation du temps restant ;
- un bouton principal peu visible ;
- deux listes séparées, Mac et drive, pour un seul objet : l'app.

**Design system**, dans un module Swift à part (`<Nom>UI`) avec des aperçus et des tests de captures d'écran :

- Couleurs par sens : sur le Mac, sur le drive, contrôlée, en cours, attention, erreur. Le tout en clair et en sombre.
- Typographie système, espacements et icônes SF Symbols cohérents.
- Composants : ligne d'app, badge d'état, progression en étapes, jauge de stockage, hiérarchie des boutons, modèles de
  fenêtres de confirmation, état vide, message de notification.
- Accessibilité (VoiceOver, navigation au clavier, contrastes) et traduction français/anglais.
- Icône de l'app et identité visuelle, partagées avec la landing page.

**Nouvelle organisation :**

- Une seule bibliothèque : chaque app a un état (sur le Mac, sur le drive, les deux, en cours), avec des filtres.
- Une fiche par app : place sur le drive, dans le cache et en écritures locales, dernier contrôle, lanceur, règle de
  cache, actions visibles.
- Une vue Stockage : le cache app par app, avec « libérer » et la limite de chaque app.
- Un centre d'activité : les tâches longues avec le temps restant, et une notification macOS à la fin.
- Un premier démarrage guidé : choix du fournisseur, clés, test de connexion, puis la première app à déplacer.
- Une barre de menus améliorée et des messages d'erreur qui disent quoi faire.

**Méthode :** maquettes dans Figma, puis 3 à 5 tests avec des utilisateurs avant de coder. Les écrans de la phase 3
sont dessinés dès maintenant pour ne pas refaire l'interface deux fois. À la fin, la landing page reprend les captures
et la vidéo de la nouvelle interface.

## Phase 3 — Cache intelligent par app (M)

- Une limite de cache par app.
- Après chaque session, réduction du cache à ce que l'app a réellement lu.
- Une option pour garder une app entièrement sur le Mac.
- Préchargement amélioré de ce qu'une app lit au démarrage.
- Statistiques : temps de lancement, volume téléchargé.

## Phase 4 — Moteur natif, sans rclone ni bash (L, le plus risqué)

- Réécrire le moteur en Swift, en gardant l'outil en ligne de commande.
- Un système de fichiers FSKit qui lit les blocs sur S3 directement et gère son propre cache, sur le modèle d'Open
  Drive.
- D'abord un prototype pour lever trois doutes :
  - `hdiutil` accepte-t-il d'ouvrir une image posée sur un volume FSKit ?
  - Les performances sont-elles au niveau sur LoL ?
  - FSKit (macOS 15.4+) est-il assez stable ?
- Garder rclone comme solution de secours pendant la transition.

## Phase 5 — Mises à jour et plusieurs Mac (M)

- Versions des images, avec retour arrière après une mise à jour ratée.
- Blocs identifiés par leur contenu, pour ne pas stocker deux fois ce qui n'a pas changé entre deux versions.
- Plusieurs Mac sur un même bucket, avec un verrou pour qu'un seul écrive à la fois.
- Détection des mises à jour de lanceur (patch Riot, par exemple), qui propose une session « Mettre à jour ».

## Phase 6 — Écosystème (en continu)

- Une liste de compatibilité par lanceur et par jeu : Steam, Battle.net, Epic, Riot, JetBrains.
- Des guides pour Backblaze B2, Wasabi, Scaleway, MinIO auto-hébergé et un NAS.
- Une estimation du coût de stockage.
- La landing page devient un site de documentation (guides, compatibilité, journal des versions).

## Versions

| Version | Contenu                                                              |
| ------- | -------------------------------------------------------------------- |
| 0.1     | Version actuelle, usage perso                                        |
| 0.2     | Phases 0 et 1 : dépôt public, landing page, première version de test |
| 0.3     | Phase 2 : nouvelle interface                                         |
| 0.4     | Phase 3 : cache intelligent                                          |
| 1.0     | Phase 4 : moteur natif                                               |
| 1.x     | Phases 5 et 6                                                        |

## Décisions à prendre

- **Public visé** : les joueurs, les développeurs avec de gros IDE, ou les deux ? Ça change l'interface (bibliothèque
  de jeux ou outil de gestion d'espace) et le message de la landing page.
- **Version minimale de macOS** : FSKit impose macOS 15.4 ou plus pour la phase 4.
- **Licence** : MIT ou Apache-2.0.
