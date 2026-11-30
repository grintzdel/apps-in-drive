# appdrive

Lancer des apps macOS dont les fichiers restent sur un drive : iCloud Drive, ou n'importe quel stockage que rclone sait monter (Cloudflare R2 par exemple). Seule la partie de l'app réellement lue est téléchargée sur le Mac.

## Principe

Deux drives possibles :

- **iCloud Drive** (par défaut) : le dossier `AppDrive` d'iCloud Drive, géré par macOS.
- **Remote rclone** (`appdrive use r2:appdrive`) : `appdrive` monte le remote dans `~/Library/Application Support/AppDrive/drive` avec `rclone nfsmount`, et garde les blocs lus dans un cache local plafonné (`APPDRIVE_CACHE_MAX`, 20 Go par défaut). Les blocs les moins récemment lus sortent du cache quand il est plein, et `evict` le vide pour une app. Le débit et l'espace libéré sont prévisibles, contrairement à iCloud (voir Limites).

```
iCloud Drive/AppDrive/<nom>/
├── image/              image disque (sparsebundle) découpée en blocs de 8 Mo
│   └── bands/0 1 2 …   chaque bloc est un fichier iCloud, téléchargé seulement quand il est lu
├── appdrive.conf       nom de l'app, bundle id, version
└── startup-bands       blocs lus au démarrage, préchargés en parallèle aux lancements suivants

~/Library/Application Support/AppDrive/
├── drive/              montage du remote rclone (drive rclone seulement)
├── cache/              blocs lus, plafonné à APPDRIVE_CACHE_MAX (drive rclone seulement)
├── mnt/<nom>/          point de montage de l'image
├── shadows/<nom>.shadow  écritures faites par l'app : restent sur le Mac, l'image du drive n'est jamais modifiée
└── state/<nom>.verified  l'app a déjà été vérifiée par macOS sur ce Mac
```

- **Image disque** : l'app garde ses liens symboliques, ses droits d'exécution, ses attributs étendus et donc sa signature, ce que le dossier iCloud ne préserve pas.
- **Dossier ordinaire, pas un paquet `.sparsebundle`** : un paquet est envoyé par iCloud d'un seul tenant (4 Go d'un coup). Dans un dossier ordinaire, chaque bloc est un fichier indépendant qu'iCloud envoie, retire du Mac et retélécharge seul.
- **Fichier shadow** : l'app peut écrire dans son propre dossier (caches, mises à jour) sans provoquer de synchronisation ni de conflit.

## Lancements

- **Premier lancement sur un Mac** : macOS vérifie la signature de l'app et lit pour ça tous ses fichiers. `appdrive` télécharge donc toute l'image en parallèle avant de lancer l'app. Ça se refait après une mise à jour (`mount --writable`).
- **Lancements suivants** : `appdrive` précharge en parallèle les blocs lus lors des sessions précédentes, puis lance l'app. Les blocs lus sont repérés grâce à leur date d'accès sur iCloud (remise à zéro avant chaque montage), et sur rclone comme ceux entrés dans le cache pendant la session.

Mesures avec GoLand (3,9 Go, 498 blocs), à froid, c'est-à-dire avec 0 octet sur le Mac au départ :

| Lancement | Blocs téléchargés | App opérationnelle |
|---|---|---|
| 1er, un bloc à la fois, vérification macOS | 496 | ~9 min |
| 2e, un bloc à la fois | 298 (2,4 Go) | ~5 min 30 |
| avec préchargement parallèle (16) | 298 (2,4 Go) | **~35 s** |

Mêmes mesures sur Cloudflare R2, connexion mesurée à 161 Mbit/s (≈ 20 Mo/s) par `networkQuality`. Les téléchargements vont à la vitesse de la connexion. L'envoi de l'image par `pack` a pris 127 s.

| Lancement | Téléchargé | App opérationnelle |
|---|---|---|
| 1er, vérification macOS (image complète en parallèle) | 3,9 Go en 263 s | ~285 s |
| 2e, cache vide, sans liste de démarrage | ~1,4 Go au fil de l'eau | ~2 min |
| cache vide, préchargement parallèle (16) | 2,0 Go en 108 s | ~150 s |
| cache déjà rempli (cas courant) | rien | ~25 s |

Sur R2, il n'y a pas besoin de lancer `evict` après chaque session : le cache est plafonné et garde les apps récemment utilisées.

## Utilisation

```bash
bin/appdrive use r2:appdrive                  # une fois pour toutes : apps sur R2 (« use icloud » pour revenir)
bin/appdrive pack ~/Applications/GoLand.app   # crée l'image sur le drive (l'original n'est pas touché)
bin/appdrive evict goland                     # libère l'espace local (iCloud : une fois l'envoi fini)
bin/appdrive run goland                       # monte l'image et lance l'app
bin/appdrive eject goland --evict             # démonte, mémorise les blocs lus, libère l'espace local
bin/appdrive run goland --evict               # lance, attend la fermeture, puis démonte et libère
bin/appdrive status goland
bin/appdrive list
```

Après le premier `evict` réussi, l'original peut être supprimé à la main pour récupérer l'espace.

Pour une app que d'autres logiciels cherchent à un endroit précis (League of Legends et le client Riot, par exemple), renommer l'original puis :

```bash
bin/appdrive link lol "/Applications/League of Legends.app"   # lien vers l'image montée
```

Le lien ne mène nulle part tant que l'image n'est pas montée : lancer l'app avec `appdrive run`, pas directement.

Autres commandes :
- `prefetch <nom>` télécharge toute l'image, pour un usage hors ligne.
- `evict <nom> --no-release` retire les blocs du Mac sans relancer les processus iCloud Drive (voir Limites).
- `mount <nom> --writable` écrit directement dans l'image du drive, pour appliquer une mise à jour de l'app. Seuls les blocs modifiés sont renvoyés. S'il reste des écritures dans le fichier shadow, il faut ajouter `--discard-shadow` : elles seront abandonnées.

Variables : `APPDRIVE_ROOT` (dossier sur le drive), `APPDRIVE_HOME` (données locales), `APPDRIVE_PARALLEL` (téléchargements simultanés, 16 par défaut).

## Limites

- `pack` a besoin temporairement d'autant d'espace libre que la taille de l'app.
- Sans connexion, seuls les blocs déjà présents sur le Mac sont lisibles. Pour partir hors ligne, lancer `prefetch` avant.
- iCloud met environ 1 s par bloc quand l'app les demande un par un. Le préchargement parallèle rend le lancement à froid acceptable quand iCloud suit : 2,4 Go en 33 s un matin, mais 18 min l'après-midi du même jour, avec une connexion à 343 Mbit/s.
- Sur macOS 27, un fichier retiré du Mac par iCloud (`brctl evict`) continue d'occuper le disque. La place revient au redémarrage du Mac, ou après relance des processus `bird`, `fileproviderd` et `cloudd` — ce que fait `evict` — parfois seulement quelques minutes plus tard.
- iCloud peut retirer de lui-même des blocs préchargés pendant une session : ils se retéléchargent à la lecture.
- Drive rclone : `rclone` doit être installé (`brew install rclone`) et le remote configuré (`rclone config`). Le remote est monté à la première commande et reste monté. Si le premier lancement d'une app plus grosse que le cache (LoL : 39 Go) dépasse `APPDRIVE_CACHE_MAX`, les blocs les plus anciens sortent du cache pendant le téléchargement et peuvent être retéléchargés pendant la vérification de macOS.
- Drive rclone : `rclone` doit être installé (`brew install rclone`) et le remote configuré (`rclone config`). Le remote est monté à la première commande et le reste ensuite. Pour une app plus grosse que le cache (LoL : 39 Go), le téléchargement complet du premier lancement dépasse `APPDRIVE_CACHE_MAX` : les blocs les plus anciens sortent du cache et peuvent être retéléchargés pendant la vérification de macOS.
- L'accès direct à iCloud par rclone (sans le client de macOS) est refusé par Apple depuis fin 2025 (erreur 400 à la connexion).
- Les apps avec anti-triche ou qui vérifient leur chemin d'installation peuvent refuser de tourner depuis une image montée.

## Tests

```bash
test/smoke.sh          # drive en dossier ordinaire, comme iCloud
test/smoke.sh rclone   # drive rclone, sur un remote local temporaire
```

Le test crée une fausse app signée et vérifie : l'aller-retour dans l'image (signature, liens symboliques, attributs étendus, contenu), l'isolation des écritures dans le fichier shadow, le mode `--writable` et la liste des blocs de démarrage. Avec `rclone`, il vérifie aussi l'envoi, le cache (premier lancement complet, puis seulement les blocs de démarrage) et `evict`. Il tourne dans un dossier temporaire, sans iCloud ni R2. Sur iCloud, `evict` et `prefetch` se vérifient à la main.
