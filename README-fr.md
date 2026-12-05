<p align="center">
  <img src="docs/media/banner.png" alt="YASSM — Yet Another Simple System Monitor" width="820">
</p>

<p align="center">
  <a href="https://github.com/jotenakis2/yassm/actions/workflows/check.yml"><img alt="checks" src="https://img.shields.io/github/actions/workflow/status/jotenakis2/yassm/check.yml?label=checks&amp;style=flat-square"></a>
  <a href="https://github.com/jotenakis2/yassm/releases/latest"><img alt="release" src="https://img.shields.io/github/v/release/jotenakis2/yassm?label=release&amp;style=flat-square&amp;color=ec4df0"></a>
  <a href="LICENSE"><img alt="license" src="https://img.shields.io/github/license/jotenakis2/yassm?label=license&amp;style=flat-square&amp;color=1ce3c0"></a>
  <img alt="Omarchy" src="https://img.shields.io/badge/Omarchy-4.5%2B-fee4b7?style=flat-square">
</p>

Version 1.8.18

[English](README.md) | **Français**

Un widget compact pour la barre d'Omarchy : CPU, RAM, swap, charge, GPU,

## Captures

![YASSM dans la barre Omarchy](docs/screenshots/bar.png)

![Les infobulles de YASSM qui s'ouvrent module par module](docs/media/yassm-demo.gif)

*Les infobulles s'ouvrant module par module — [démonstration complète, MP4 de 41 s](https://github.com/jotenakis2/yassm/releases/download/1.5.0/yassm-demo.mp4).*

| Infobulles | |
| --- | --- |
| ![CPU](docs/screenshots/tooltip-cpu.png) | ![RAM](docs/screenshots/tooltip-memory.png) |
| ![Réseau](docs/screenshots/tooltip-net.png) | ![Batterie](docs/screenshots/tooltip-battery.png) |
| ![Disque](docs/screenshots/tooltip-disk.png) | ![Alertes](docs/screenshots/tooltip-alerts.png) |

<img src="docs/screenshots/settings.png" alt="Panneau de configuration" width="380">

D'autres dans [`docs/screenshots`](docs/screenshots).

## Installation

```bash
omarchy plugin add https://github.com/jotenakis2/yassm.git --enable
```

Le widget est activé dans sa section par défaut. Pour le déplacer :

```bash
omarchy plugin enable io.github.jotenakis2.yassm --section left
```

Utilisez `left`, `center` ou `right`.

Les fenêtres flottantes ouvertes depuis le widget (commande, capteurs, alertes,
btop, htop) prennent leur taille dans un fragment écrit par le plugin.
Hyprland doit le charger une fois : ajoutez cette ligne à
`~/.config/hypr/hyprland.lua`

```lua
require("hypr.yassm-windows")
```

Le plugin ne modifie jamais `hyprland.lua` lui-même. Sans la ligne, le widget
fonctionne normalement et le réglage de taille n'a simplement aucun effet (le
panneau de réglages le signale) ; avec elle, les fenêtres s'ouvrent flottantes à
la taille choisie.

## Ce qu'il affiche

Le widget fonctionne dans une barre horizontale comme verticale : en vertical,
les modules s'empilent en icônes et les valeurs restent dans les infobulles. Il
respecte la largeur de l'emplacement d'une barre verticale, et les infobulles
s'ouvrent sur le côté de la barre.

| Module | Valeur |
| --- | --- |
| CPU | utilisation % |
| RAM | utilisée % |
| Swap | utilisée % (masqué sans swap) |
| Charge | file d'attente, en % normalisé par CPU (peut dépasser 100) |
| GPU | utilisation % ; `--%` seulement si aucun compteur n'existe ; puissance et mémoire dans l'infobulle |
| Disque | utilisation de la racine % |
| Réseau | débits ↓ et ↑, ou icône barrée hors ligne |
| Température | capteur le plus chaud en °C |
| Batterie | niveau %, avec une icône d'état |
| Uptime | minutes sous une heure, puis `hMM` |
| Alertes | icône seule, quand une alerte est active |

L'ordre et la visibilité de chaque module sont configurables.

## Clics

| Clic gauche sur | Ouvre |
| --- | --- |
| CPU, charge, GPU, RAM, swap | `btop`, ou `htop` si `btop` manque |
| disque | le gestionnaire de fichiers par défaut (dossier personnel) |
| température | le rapport `sensors` complet dans un terminal flottant |
| réseau | le **Test de débit** d'Omarchy |
| batterie, uptime | le menu **Système** d'Omarchy (actions d'alimentation) |
| alertes | la dernière heure de warnings/erreurs, les unités systemd en échec et les zombies avec leur parent |

Le bouton qui ouvre les **Réglages** se choisit dans **Clics** (clic droit
par défaut) ; l'autre déclenche l'action du module. Chaque cible se règle par
module dans **Clics** (préréglage, application installée, commande
personnalisée lancée dans un terminal flottant qui attend Entrée, commande
interactive lancée dans le même terminal mais qui se ferme avec le programme —
`syswatch`, `htop` — ou *Rien* pour neutraliser le clic). Un clic
hors des modules garde la cible générique : `btop`, puis `htop` ; les Réglages
si aucun des deux n'est installé.

## Infobulles

Un clic du milieu sur un module épingle son infobulle — l'épingle en haut à
droite de la bulle indique l'état, un second clic la libère.

Survolez un module pour ses détails. **Données étendues** ajoute les lignes
marquées ci-dessous.

- **CPU** : un graphe braille des cinq dernières minutes, utilisation par cœur ; top
  des processus utilisateur, réparti entre
  vous, root et les autres comptes, chaque ligne indiquant son propriétaire ;
  PSI et
  fréquences par cœur (étendu) ;
- **RAM** : un graphe braille des cinq dernières minutes, total, utilisée,
  disponible ; top des processus utilisateur, réparti
  entre vous, root et les autres comptes, chaque ligne indiquant son
  propriétaire ;
  tampon, cache, la valeur « utilisée » façon htop et PSI (étendu) ;
- **Swap** : un graphe braille des cinq dernières minutes, usage par périphérique,
  détails zram et zswap (étendu ; ils affichent *Vide* tant que rien n'est
  compressé) ;
- **Disque** : un graphe braille du débit des cinq dernières minutes en échelle
  logarithmique — une rangée = un facteur constant — les lectures en couleur
  normale et les écritures empilées au-dessus en atténué, pour que le trafic de
  fond reste visible sous une rafale ; usage par système de fichiers local et
  montages NFS/CIFS
  (interrogés à l'ouverture de l'infobulle ; un montage qui ne répond pas en
  2 s est omis) ; débits d'E/S, PSI et E/S par processus (étendu) ;
- **Réseau** : un graphe braille du débit des cinq dernières minutes (↓ + ↑,
  logarithmique, la part montante empilée au-dessus et atténuée), débits et
  totaux de session (conservés d'un redémarrage du shell à l'autre, remis à
  zéro au reboot), IP LAN et SSID ; les données
  étendues ajoutent l'IP Gateway, l'IP WAN (avec le drapeau du pays), le nom de
  l'interface, la puissance et la fréquence Wi-Fi, ainsi qu'un ping de latence
  vers omarchy.org (à l'ouverture puis à chaque intervalle lent tant que
  l'infobulle reste ouverte) ;
- **Température** : un graphe braille du **capteur le plus chaud** sur la
  cinq dernières minutes — échelle absolue de « chaud − 10 » à « critique + 10 » °C
  (30–70 °C avec les seuils par défaut), ou pic de la fenêtre — puis tous les
  capteurs gardés dans les réglages et ventilateurs, du plus chaud au plus
  froid ; une zone thermique qui recopie une lecture hwmon est le même capteur
  physique et n'apparaît qu'une fois, sous le nom hwmon que `sensors` affiche ;
- **Batterie** : un graphe braille du flux en watts — normal en décharge,
  atténué en charge, consommation de la machine sur secteur — état, temps
  restant, débit lissé sur 15 minutes et l'autonomie qu'il implique ;
  puissance batterie et système,
  température du pack, cycles et santé (étendu) ;
- **Uptime** : temps depuis le démarrage ; âge et date d'installation, date
  de la dernière mise à jour des paquets (étendu) ;
- **GPU** : un graphe braille des cinq dernières minutes, utilisation (via
  `gpu_busy_percent`, ou calculée depuis le compteur AGX sur Apple Silicon),
  puissance, et détail de la mémoire GPU
  (objets et pilote) quand le noyau expose `gpu_memory` ;
- **Charge** : un graphe braille des cinq dernières minutes ; **Alertes** : résumé
  court, ou liste des alertes (unités en échec, zombies avec leur parent,
  disque/RAM, santé de la batterie sous 20 %).

Données étendues ajoute les fréquences et PSI CPU, les E/S disque et par
processus, les détails swap/zram/zswap, la puissance et la fréquence Wi-Fi, les IP
Gateway et WAN (avec leur drapeau), le ping de latence NET, les dates
d'installation et de dernière mise à jour, et la puissance, la température,
les cycles et la santé de la batterie.

La petite valeur « htop » de l'infobulle RAM applique la définition d'htop
pour estimer la mémoire utilisée (MemTotal - MemFree - Buffers - Cache +
Shmem). La 1ère colonne de la ligne « Utilisée » est déduite de l'estimation
MemAvailable du noyau : MemTotal - MemAvailable (comme l'outil cli free).

## Graphes

Neuf infobulles s'ouvrent sur cinq minutes d'historique en braille : un
échantillon par tick rapide, 300 au rythme par défaut. Tous les graphes font la
même largeur (250 px avec la police par défaut, 35 caractères), centrés dans
leur infobulle, donc les mêmes cinq minutes se lisent pareil partout. Une règle
sous chaque graphe marque les minutes, de `-5m` à `0m`, atténuée comme le texte
secondaire. La flèche du titre de section compare la dernière minute à la minute
précédente.

Les graphes peuvent être désactivés, et leur échelle choisie, dans
**Réglages → Affichage**.

Les historiques sont conservés dans `~/.local/state/yassm/history.json` :
un redémarrage du shell ne les vide plus.

| Infobulle | Séries | Échelle | Couleur |
| --- | --- | --- | --- |
| CPU, RAM, swap, charge, GPU | une | absolue 0-100 %, ou pic de la fenêtre | normale |
| Capteurs | capteur le plus chaud | chaud − 10 à critique + 10 °C, ou le pic | normale |
| Disque | lectures + écritures | logarithmique, 64 Kio/s à la puissance de deux suivante | lectures normales, écritures empilées au-dessus, atténuées |
| Réseau | descendant + montant | logarithmique | descendant normal, montant empilé au-dessus, atténué |
| Battery | flow in watts | peak of the window | discharge normal, charge dimmed; on mains, the machine's draw |

Les deux échelles logarithmiques existent parce qu'un débit n'a pas de sens en
0-100 % : en linéaire, une seule rafale écrase le reste de la fenêtre de trafic de fond en
une ligne. Les pourcentages gardent une échelle linéaire, où la hauteur se lit
comme la valeur.

## Choix de conception

| Choix | Pourquoi |
| --- | --- |
| Un seul échantillonneur pour tout le shell | les configurations multi-écrans partagent les lectures `/proc` et les timers |
| Échantillonnage selon les modules | un module masqué arrête ses lectures et ses timers |
| Aucun processus résident | chaque auxiliaire est un script éphémère encadré par `timeout` |
| Colonnes fixes dans les infobulles | les valeurs ne bougent pas, la bulle ne tremble pas |
| Graphes de cinq minutes, largeur fixe | la même fenêtre partout, et pas de défilement dans une bulle |
| Échelles linéaires pour les pourcentages, logarithmiques pour les débits | 47 % se lit 47 %, et un fond de 500 Kio/s reste visible sous une rafale |
| De la couleur seulement là où elle signifie quelque chose | les seuils colorent la barre ; dans les graphes, l'atténué marque la direction secondaire |
| Les réglages restent dans `shell.json` | un seul fichier que le shell possède, sauvegardé à côté par le widget |

## Couleurs

Quand la case **Couleurs** est cochée (par défaut), les valeurs prennent les
couleurs verte/orange/rouge du thème ; décochée, elles gardent la couleur
normale de la barre. Les seuils s'appliquent à la valeur arrondie affichée :

| Module | Normale | Verte | Orange | Rouge |
| --- | --- | --- | --- | --- |
| CPU, RAM, swap, GPU | < 10 % | 10–32 % | 33–65 % | ≥ 66 % |
| Disque | < 20 % | 20–32 % | 33–89 % | ≥ 90 % |
| Charge | < 10 % | 10–49 % | 50–89 % | ≥ 90 % |
| Réseau | < 10 KiB/s | 10–499 KiB/s | 500–999 KiB/s | ≥ 1000 KiB/s |
| Batterie | ≥ 50 % | 20–49 % | 11–19 % | ≤ 10 % |
| Température | < 40 °C | 40–49 °C | 50–59 °C | ≥ 60 °C |

La batterie suit une logique inversée : plus la valeur baisse, plus la couleur
est alarmante. Les seuils sont modifiables par famille dans les Réglages. Avec
Couleurs, l'icône de batterie passe au vert sur secteur ; la valeur garde la
couleur normale de la barre.

## Alertes

Le module reste masqué tant que tout va bien : unité systemd en échec, zombie
de plus de 60 s, racine ou RAM à 95 % ou plus, ou santé de la batterie à 20 %
ou moins. Son icône donne la gravité, l'infobulle en liste la cause. Il
apparaît aussi lorsqu'un **outil requis** manque, même si Alertes est désactivé.

## Sauvegarde des réglages

Le widget conserve une copie de sa propre entrée — les options stockées dans
`~/.config/omarchy/shell.json`, module par module et seuil par seuil — dans
`~/.local/state/yassm/settings.json`, mise à jour à chaque changement. Si le
widget disparaît de la barre, une commande le remet en place avec ses réglages :

```bash
bash ~/.config/omarchy/plugins/io.github.jotenakis2.yassm/restore-settings.sh
```

Il le réinsère après `omarchy.menu` et rejoue chaque option via
`omarchy bar set` ; `--dry-run` affiche les commandes à la place.

## Réglages

Clic droit sur le widget. Le panneau a cinq sections, ouvertes une à la fois
(déplier l'une replie les autres) :

- **Modules** : activer/désactiver, glisser la poignée pour réordonner ;
- **Affichage** : cadres, fond des modules, bordure, rayon des coins, couleurs,
  données étendues, graphes des infobulles (activer/désactiver et échelle :
  absolue 0–100 % ou pic de la fenêtre ; un graphe fait la largeur de son
  infobulle), espacements, opacité des infobulles,
  opacité du texte secondaire, séparateurs de sections (actifs ou non,
  plein/pointillés/points), taille des fenêtres flottantes, processus
  affichés ;
- **Capteurs** : un interrupteur par capteur de température et par
  ventilateur détecté, plus un interrupteur maître « Tout masquer / Tout
  afficher ». Un capteur masqué disparaît de l'infobulle Température ; le
  graphe continue d'utiliser le plus chaud, son échelle ne bouge donc pas. Le
  crayon renomme un capteur affiché dans l'infobulle (un nom vide rétablit le
  libellé du pilote) ;
- **Seuils** : utilisation, disque, charge, réseau, batterie, température.
  Masqués tant que **Couleurs** est désactivé ;
- **Clics** : la cible de chaque module (un préréglage, une application
  installée — les applications terminal s'ouvrent dans un terminal —, une
  commande personnalisée qui attend Entrée, une commande interactive, ou
  rien) ;
- **Intervalles** : échantillonnage rapide (1–5 s) et lent (5–30 s).

Les préférences sont stockées dans `~/.config/omarchy/shell.json`.

### Fenêtres flottantes

Les fenêtres ouvertes par un clic (commande personnalisée, rapport capteurs,
rapport d'alertes, btop, htop) sont dimensionnées par Hyprland. La section
**Affichage** écrit la taille choisie dans `~/.local/state/yassm/window-size.lua`
(mode 0600) et demande un rechargement à Hyprland. Le fragment de règles
`~/.config/hypr/yassm-windows.lua` est écrit **une fois** et lit ce fichier
d'état ; il n'est plus jamais remplacé ensuite, donc une sauvegarde d'éditeur
dedans ne peut plus être perdue par un changement de taille. Aucun des deux
n'est `hyprland.lua`, qui reste le vôtre. Ajoutez
`require("hypr.yassm-windows")` une fois dedans (voir **Installation**) ; le
panneau le rappelle tant que la ligne manque. Les tailles sont en pixels
logiques ; Hyprland ignore les pourcentages dans une règle de taille. Une
configuration en `hyprland.conf` n'est pas touchée et le réglage signale une
erreur. Le fragment est créé via son chemin résolu : une copie gérée en symlink
(dotfiles) le reste. Un fragment généré par une ancienne version est migré une
fois, et seulement tant qu'il correspond octet pour octet à l'ancien modèle ; un
fragment que vous avez modifié n'est pas touché. Le mode et les ACL sont
préservés à la création ou à la migration, et le changement s'arrête s'ils ne
peuvent pas l'être. Un seul changement tourne à la fois ; si Hyprland le
refuse, la taille précédente (et le fragment précédent, quand cette exécution
l'a créé ou migré) est restaurée, et seulement tant que le fichier contient
encore ce que l'exécution y a écrit.

## Performances

YASSM est optimisé pour rester léger : environ **0,07 % de la machine** au
rafraîchissement par défaut (1 s), aucun processus résident, et les modules
masqués arrêtent l'échantillonnage. Mesures :
[performance-fr.md](performance-fr.md).

## Prérequis

Omarchy 4.5+, `bash`, `awk`, coreutils, `findmnt`, `ps` et `systemd`. En option :
`btop` ou `htop` (cible du clic gauche), `curl` et `ip` (adresses réseau et drapeau du pays),
`nmcli` (fréquence Wi-Fi), `ping` (latence NET), `nvidia-smi` (GPU NVIDIA),
`less` (rapports des alertes et des capteurs), `sensors` (rapport des
capteurs), UPower et NetworkManager (batterie et SSID). Un
outil optionnel manquant masque simplement le champ correspondant.

Le widget nécessite une barre horizontale ; il est masqué sur une barre
verticale.

## Mise à jour

```bash
omarchy plugin update
```

Les réglages sont dans `shell.json` ; aucun fichier de configuration à
migrer.

## Désinstallation

```bash
omarchy plugin disable io.github.jotenakis2.yassm
omarchy plugin remove io.github.jotenakis2.yassm
```

`remove` supprime le dossier : poussez le dépôt ou gardez une archive avant.

## Licence

MIT — voir [`LICENSE`](LICENSE).
