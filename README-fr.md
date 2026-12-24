<p align="center">
  <img src="docs/media/banner.png" alt="YASSM — Yet Another Simple System Monitor" width="820">
</p>

<p align="center">
  <a href="https://github.com/jotenakis2/yassm/actions/workflows/check.yml"><img alt="checks" src="https://img.shields.io/github/actions/workflow/status/jotenakis2/yassm/check.yml?label=checks&amp;style=flat-square"></a>
  <a href="https://github.com/jotenakis2/yassm/releases/latest"><img alt="release" src="https://img.shields.io/github/v/release/jotenakis2/yassm?label=release&amp;style=flat-square&amp;color=ec4df0"></a>
  <a href="LICENSE"><img alt="license" src="https://img.shields.io/github/license/jotenakis2/yassm?label=license&amp;style=flat-square&amp;color=1ce3c0"></a>
  <img alt="Omarchy" src="https://img.shields.io/badge/Omarchy-4.5%2B-fee4b7?style=flat-square">
</p>

Version 2.5.99

[English](README.md) | **Français**

Un widget compact pour la barre d'Omarchy : CPU, RAM, swap, charge, GPU,
disque, réseau, capteurs, puissance (batterie et rails machine), uptime,
paquets et alertes, chacun avec une infobulle détaillée. Avec des widgets de bureau depuis
YASSM 2.0.

## Nouveautés de la 2.5

### Menu Réglages repensé
- **Options repliées et hiérarchisées** : dans Bar widgets, Bar tooltips et Desktop widgets, chaque widget/module déplie désormais ses propres réglages (texte/icône/valeur/cadre, données étendues, affichage conditionnel, seuils, action de clic, options propres au module), avec les sections **Contenu**, **Processus** et **Placement** regroupées au même endroit. Déplier un élément replie les autres de la même liste.
- **Seuils par widget** (CPU, RAM, swap, GPU, disque, E/S disque, réseau, charge, batterie, température) et **affichage conditionnel avec délai** : un widget n'apparaît qu'après X secondes de condition tenue ; une infobulle épinglée le garde visible.
- **Infobulles de barre désactivables** par widget ou globalement ; épinglage conservé même en cliquant ailleurs.
- **Réglages plus agiles** : panneau préchargé et conservé entre les ouvertures, **import appliqué en une seule écriture** au lieu d'une par clé, imports/exports durcis (clés sensibles, commandes de clic, cartes rejetées sans effacer l'existant) et messages d'aide alignés sur le comportement réel.

### Widgets de bureau
- **Tables de processus sur le bureau** : les bulles CPU, RAM et DISK affichent enfin leurs processus, avec un sous-menu **Processus** propre au bureau (mode Par processus / Par app, nombre de lignes 1–30, indépendant de la barre).
- **SWAP in RAM** retrouve ses valeurs zram sur le bureau.

### Affichage et personnalisation
- **Couleurs adaptatives par cible** : choisissez ce qui suit les seuils et états — Valeur, Icône, Texte, Bordure ou Tout — avec un **délai** avant application.
- **Nouvelles lectures** : DISK en valeur E/S, LOAD en absolu ou relatif, NET en segment unique par défaut, unité `/s` sur les débits, valeurs en accents dans les graphes.

### Surveillance système
- **Multi-GPU complet** (jusqu'à 4 cartes : VRAM, température, puissance, % busy) avec **gate runtime-PM strict** : une carte NVIDIA ou AMD qui peut s'endormir n'est lue que dans une fenêtre partagée de 500 ms, puis laissée tranquille pendant son cooldown ; une carte endormie n'a plus de lignes de processus, une carte en cooldown garde les siennes.
- **Nouveaux collecteurs par processus** : trafic TCP par processus (NET étendu) et usage moteur/mémoire GPU (DRM `fdinfo` + `nvidia-smi pmon`), sans root.
- **Tendances LOAD** : la section STATS de LOAD devient un vrai graphe de courbes intitulé **tendances** pour chaque métrique gardée (Charge, CPU, RAM, Temp, GPU, Puissance), aux couleurs du thème, avec min/max sur la courbe lissée, dernière moyenne par minute à droite et graduations de temps ; **Affichage Stats** choisit **Graphe** ou l'ancien **Tableau** par surface.
- **Systemd dans LOAD** (services et timers actifs/en cours, système et `--user`), **tableau Disques** (R/W/busy), déduplication des montages, **puissance CPU RAPL**, date actuelle dans UPTIME.
- **Températures hors cadre** : le graphe des capteurs trace les valeurs négatives et au-dessus de 100 °C au lieu de les écrêter.
- **Enregistreur long terme** : flux `CSV.zst` privés (échantillons + top 5 CPU/RAM toutes les 30 s), rétention par âge et taille, prêt à analyser (prompt copiable).
- **Profil minimal par défaut** : barre courte (Réglages, LOAD, CPU, RAM, NET), 2 s de rafraîchissement, sources et modules activables à la demande ; les scripts auxiliaires ne tournent qu'au premier usage.

### Sécurité et fiabilité
- **Identité des processus complète** : l'heure de démarrage accompagne désormais toutes les tables (CPU, RAM, DISK, NET, GPU) ; une action sans identité valide est refusée, le PID 1 (démarrage à 0) reste ciblable, et un PID réutilisé ne peut plus recevoir un signal à la place du processus affiché.
- **Scripts durcis** : état et instantanés bornés et vérifiés (propriétaire, taille, fichiers spéciaux), assainissement Unicode cohérent partout, troncature UTF-8 sûre, budgets de temps respectés (mises à jour 45 s, alertes).

## Nouveautés de la 2.4

- **Actions dans les infobulles figées.** Épinglez une infobulle puis mettez-la
  en pause pour figer son affichage ; cliquez un PID pour envoyer TERM ou KILL
  via une boîte de confirmation, ou un point de montage dans DISK pour ouvrir
  le gestionnaire de fichiers.
- **Décompte CPU.** Choisissez Par machine ou Par cœur séparément pour le CPU
  global et le CPU des processus dans Réglages → Données.
- **Évolutions de CHARGE.** Échelle collante 100 → 120 → 150 %, tableau Stats
  de moyennes glissantes par minute, et limite de capteurs affichés dans la
  barre.
- **Un widget Réglages dans la barre.** Le glyphe Réglages est installé par
  défaut, ouvre le panneau au clic, affiche la version de YASSM au survol et
  peut masquer son cadre indépendamment.
- **Tableau par processus dans DISK.** `processus (user)` reprend la grille
  PID / Processus / E/S / Utilisateur de CPU et RAM, une ligne par PID.
- **Finitions des graphes.** Les libellés de la règle restent à un espace des
  premier et dernier ticks, les échelles sont collées au bord de la bulle, et
  le nouveau rôle Graph legend sépare échelles et pics des ticks de l'axe.

*La liste complète est dans le [journal des versions](CHANGELOG.md).*

## Captures

![YASSM dans la barre Omarchy](docs/screenshots/bar.png)

![Les infobulles de YASSM qui s'ouvrent module par module](docs/media/yassm-demo.gif)

*Les infobulles qui s'ouvrent module par module — [démonstration complète, MP4 de 15 s](docs/media/yassm-demo.mp4).*

*Les widgets de bureau sur un thème sombre et sur un thème clair :*

![Les widgets de bureau de YASSM sur un thème sombre](docs/screenshots/desktop-dark.png)

![Les widgets de bureau de YASSM sur un thème clair](docs/screenshots/desktop-light.png)

*Le panneau de réglages, section par section : Données, Widgets de barre,
Infobulles de barre, Widgets de bureau et Thème — [visite des Réglages, MP4 de 10 s](docs/media/yassm-settings-demo.mp4).*

<table>
  <tr>
    <td><img src="docs/screenshots/settings-data.png" alt="Réglages : Données" width="340"></td>
    <td><img src="docs/screenshots/settings-bar.png" alt="Réglages : Widgets de barre" width="340"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/settings-tooltip.png" alt="Réglages : Infobulles de barre" width="340"></td>
    <td><img src="docs/screenshots/settings-desktop.png" alt="Réglages : Widgets de bureau" width="340"></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><img src="docs/screenshots/settings-theme.png" alt="Réglages : Thème" width="340"></td>
  </tr>
</table>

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
| GPU | utilisation % ; `--%` seulement si aucun compteur n'existe ; mémoire dans l'infobulle ; puissance et température (étendu) |
| Disque | utilisation de la racine %, ou le débit d'E/S le plus actif en `/s` (Widgets de barre → Disque → Valeur) |
| Réseau | débits ↓ et ↑ en `/s`, ou icône barrée hors ligne |
| Capteurs | capteur le plus chaud en °C |
| Puissance | le niveau de batterie avec son icône d'état ; la consommation machine quand il n'y a pas de batterie |
| Uptime | minutes sous une heure, puis `hMM` |
| Paquets | tous les paquets que porte la machine : pacman, flatpak, mise et les plugins Omarchy locaux |
| Alertes | icône et nombre d'alertes actives, quand une alerte est active |

Chaque affichage (widgets de barre, widgets de bureau) choisit ses modules et
son ordre ; la section Données choisit les sources échantillonnées.

## Clics

| Clic gauche sur | Ouvre |
| --- | --- |
| CPU, charge, GPU, RAM, swap | `btop`, ou `htop` si `btop` manque |
| disque | le gestionnaire de fichiers par défaut (dossier personnel) |
| capteurs | le rapport `sensors` complet dans un terminal flottant |
| réseau | le **Test de débit** d'Omarchy |
| puissance, uptime | le menu **Système** d'Omarchy (actions d'alimentation) |
| alertes | la dernière heure de warnings/erreurs, les unités systemd en échec et les zombies avec leur parent |

Le bouton qui ouvre les **Réglages** se choisit dans **Clics** (clic droit
par défaut, clic gauche, ou double-clic gauche), tout comme le bouton
d'épinglage de l'infobulle (clic du milieu par défaut, ou droit/gauche/double-clic) ; le
bouton des Réglages est prioritaire si les deux utilisent le même clic. Le
bouton restant déclenche l'action du module. **Clics** ne liste que les modules
présents dans la barre : en masquer un laisse sa cible en place, et la ligne
revient avec le module. Chaque cible se règle par module dans **Clics**
(préréglage, application installée, commande personnalisée
lancée dans un terminal flottant qui attend Entrée, commande interactive
lancée dans le même terminal mais qui se ferme avec le programme — `syswatch`,
`htop` — ou *Rien* pour neutraliser le clic). Une commande personnalisée ou
interactive ouvre son champ sur la ligne du menu déroulant, à sa gauche, pour
que le menu et sa liste gardent la même place quel que soit le choix ; la
carte des réglages est 50 px plus large pour lui faire de la place. Choisir
une cible personnalisée ou interactive ouvre son champ de commande sans
remplacer la cible courante tant qu'aucune commande n'est saisie ; une
commande vide laisse l'action de clic précédente en place. Une
commande personnalisée s'exécute avec ton utilisateur, à partir du texte exact
saisi dans les Réglages : le plugin ne lance aucun autre shell, et le clic
réseau passe au Test de débit d'Omarchy, le service externe qu'il nomme. Un clic
dans l'espace entre deux modules ne fait rien : seul le cadre d'un module
déclenche son action.

## Widgets de bureau

Les infobulles des modules peuvent rester sur le bureau comme des surfaces
permanentes et transparentes aux clics : sur le papier peint, sous toutes les
fenêtres, sur l'écran choisi dans **Réglages → Widgets de bureau**.

### Emplacement

- **+** ajoute un widget. Il prend l'un des six coins proposés pour le sens
  d'**Empilement** courant : en colonne, à gauche, au milieu ou à droite, en
  haut ou en bas ; en ligne, à gauche ou à droite, en haut, au milieu ou en
  bas.
- Les modules d'un même coin partagent une seule surface ; **Empilement** les
  dispose en colonne (vertical) ou en ligne (horizontal).
- L'écran, l'opacité, la marge et l'espacement sont partagés par les piles.
- **Espaces de travail** garde les piles sur tous les espaces (par défaut) ou
  sur un ensemble choisi. Ce sont les numéros que la barre affiche, dix par
  écran : « 2 » désigne donc le deuxième espace de l'écran même si Hyprland
  lui donne l'id 12. Hyprland ne lie aucune surface layer à un espace : la
  surface est démontée ailleurs plutôt que déplacée, et revient avec un
  contenu à jour. Une config d'avant ce sélecteur (un numéro ou `all`) se lit
  toujours de la même façon.

### Dimensions

- En colonne, chaque widget d'une pile prend sa largeur la plus large,
  plafonnée à 450 px ; en ligne, chaque widget prend sa hauteur la plus haute.
- Chaque pile est réduite d'un bloc quand elle ne tient pas, indépendamment
  des autres.
- En colonne, les séparateurs de section remplissent cette largeur partagée :
  un widget dont les lignes sont étroites (GPU, swap) trace quand même ses
  filets d'un bord à l'autre, avec le graphe centré dedans, au lieu de garder
  un filet court à sa largeur naturelle.

### Données étendues et graphes

- **Données étendues** a son propre interrupteur dans **Infobulles de barre**
  et dans **Widgets de bureau**. Celui du bureau ajoute les lignes étendues
  aux piles, est désactivé par défaut, et redimensionne les piles
  immédiatement, même sous une fenêtre.
- **Afficher le graphique** dans **Infobulles de barre** et dans **Widgets de
  bureau** a chaque fois son **Échelle** : en désactiver un ne retire
  l'historique que de cette surface.

### Affichage

- Les widgets de bureau ont leur propre masquage des adresses (affiché
  seulement tant qu'un widget NET est sur le bureau ; la valeur est conservée
  quand elle part), leurs propres séparateurs de sections et leur propre
  opacité du texte secondaire.
- **Titre texte** et **Titre logo** choisissent si le titre d'un widget montre
  le nom du module, l'icône du segment de barre (un éclair pour Puissance), ou
  les deux.
- Un curseur limite une infobulle ou un widget **Capteurs** aux X capteurs
  sélectionnés les plus chauds (0 = tous, plafonné au nombre sélectionné) ;
  l'infobulle de barre et le widget de bureau ont chacun leur limite.

### Comportement

- Les piles laissent la place réservée par la barre : une pile en haut à
  droite commence sous une barre haute, et une barre verticale la décale sur
  le côté.
- Chaque widget affiche le contenu de l'infobulle du module, y compris les
  tables de processus CPU/RAM/DISK et les lignes étendues NET/GPU, et répète
  la valeur courante à droite de son titre (`21 %`, `7,3 Gio`, `61 °C`). Elle suit l'échantillon collecté, que le module soit
  affiché ou non dans la barre.
- Pour le réseau et le disque, le titre affiche un débit orienté : le réseau
  la direction la plus active des deux (`↓ 32M/s`, `↑ 4,1M/s`), le disque le
  débit instantané d'E/S avec sa direction (`R 16M/s` lecture, `W 8M/s`
  écriture). Dans le segment de barre la direction est en minuscules
  (`r`/`w`), et l'infobulle de barre la reprend.
- Une pile visible suit l'intervalle rapide. Dès qu'une fenêtre la recouvre
  entièrement, elle ne tire son contenu qu'une fois par minute ;
  l'échantillonneur continue, donc les graphes restent
  complets et la pile est à jour dès qu'elle est révélée. Un recouvrement
  partiel la laisse à l'intervalle rapide.
- Une source est échantillonnée tant qu'elle est cochée dans Données, même si
  la barre la cache ; la décocher masque aussi son widget de bureau.
- YASSM reste dans la barre (la liste Widgets de barre garde au moins un
  consommateur), donc une instance existe toujours et les piles ont du
  contenu à afficher.
- Les piles ne prennent aucun clic ; on retire un module, ou tous, au même
  endroit.

## Infobulles

Le bouton d'épinglage (clic du milieu par défaut, réglable dans **Clics**)
épingle l'infobulle d'un module — l'épingle en haut à droite du widget
indique l'état, une seconde pression la libère. Cliquer dans une autre
fenêtre (par exemple un terminal) libère la saisie pour que cette fenêtre
reçoive le clic et le clavier, sans fermer ni désépingler l'infobulle. Sur une infobulle épinglée,
un bouton pause au milieu de la ligne de titre fige son affichage ; le même
bouton reprend le direct. Quand l'infobulle est figée, cliquer sur un PID
d'une table de processus ouvre une boîte de confirmation qui affiche le PID
et la ligne de commande complète du processus, avec **TERM** (SIGTERM),
**KILL** (SIGKILL) et **CANCEL** ; pour une ligne en mode App, la boîte
liste tous les PID du groupe sur sa ligne PID et affiche le nom de
l'app/processus au bout à droite de son titre. Quand l'infobulle est figée, cliquer sur un point de
montage de l'infobulle DISK vérifie qu'on peut y entrer puis ouvre le
gestionnaire de fichiers par défaut à cet emplacement, ou signale que l'accès
est refusé. Chaque boîte de processus relève le PID, la ligne de commande et
le temps de démarrage dans `/proc/<pid>/stat` ; les lignes RAM et réseau
portent désormais aussi ce temps de démarrage, comme les lignes CPU et
disque, si bien que TERM ou KILL ouvre un pidfd, vérifie le temps de démarrage
puis signale via `pidfd_send_signal`, afin qu'un processus dont le PID a été
réutilisé ne soit jamais signalé par erreur. Seuls les processus de
l'utilisateur courant peuvent être signalés : pour un processus d'un autre
utilisateur, y compris root, la boîte affiche un avertissement, masque TERM
et KILL et propose **COPIER LE PID**, **COPIER TERM** (`kill -TERM <pid>`) et
**COPIER KILL** (`kill -KILL <pid>`) pour agir manuellement. Aucune élévation
de privilèges n'est demandée. L'aide nécessite Python 3.

Survolez un module pour ses détails. **Données étendues** ajoute les lignes
marquées ci-dessous ; elle est active pour l'infobulle de barre et désactivée
pour les piles de bureau par défaut.

- **CPU** : un graphe braille de la fenêtre choisie, utilisation par cœur
  sur quatre colonnes (deux colonnes larges avec les fréquences en mode
  étendu, davantage seulement au-delà de 20 cœurs), les colonnes réparties sur
  la largeur du widget, cœurs lus `01 → 4 %`, le numéro atténué sur les
  widgets de bureau ; le top des processus utilisateur, une ligne par PID avec
  une colonne PID étroite et alignée à gauche et un en-tête PID / Processus / CPU / Utilisateur,
  au-dessus de la répartition vous / root / autres ; PSI — 10s/60s/300s sur
  une ligne, à gauche, au centre et à droite — et fréquences par cœur
  (étendu) ;
- **RAM** : un graphe braille de la fenêtre choisie, total, utilisée,
  disponible et cache — deux colonnes, libellé au bord gauche et taille au
  bord droit, dans la vue par défaut de la barre et sur les widgets de bureau ;
  le top des processus utilisateur, une ligne par PID avec une colonne PID
  étroite et alignée à gauche et un en-tête PID / Processus / RAM /
  Utilisateur, au-dessus de la
  répartition vous / root / autres ; tampon, partagée, la valeur
  « utilisée » façon htop et PSI (étendu). **SWAP en RAM** dans Réglages →
  Infobulles de barre (et → Widgets de bureau) reprend les mesures du Swap
  sous le widget RAM — occupation, périphériques, zram et zswap, sans graphe ni
  titres devices/zram/zswap — avant la table des processus ; les lignes
  suivent le réglage Étendu du module Swap ;
- **Swap** : un graphe braille des cinq dernières minutes, usage par
  périphérique, détails zram et zswap (étendu ; ils affichent *Vide* tant que
  rien n'est compressé). Dans la liste étendue de l'infobulle de barre, le nom
  reste au bord gauche et `utilisé / total (%)` s'aligne à droite sur une même
  largeur de table, sans deux-points ; la vue étendue du bureau garde ses
  lignes à deux-points. Une taille nulle s'écrit `0`, pas `0 GiB`. La vue par
  défaut nomme les pools utilisés — `zram`, `zswap` ou les deux — dans une
  seconde colonne au bord droit, sur les deux surfaces, tandis que la vue
  étendue les liste comme l'infobulle de barre ;
- **Disque** : un graphe braille du débit des cinq dernières minutes,
  logarithmique par défaut (linéaire sur demande), intitulé **tendance** — une
  rangée = un facteur constant sur l'échelle log. **Empilé** (le défaut) garde
  le total avec les lectures en couleur normale et les écritures empilées
  au-dessus en atténué, pour que le trafic de fond reste visible sous une
  rafale ; **Miroir** place les écritures au-dessus de la ligne zéro et les
  lectures en dessous, écritures atténuées et lectures en encre normale, avec une marque W/R à droite et une
  échelle ±max propre à chaque moitié, comme le graphe NET (qui garde ↑/↓) ; usage
  uniquement pour les montages cochés dans Réglages → Données → Montages
  (`/` est toujours actif et le seul coché par défaut ; `/boot`, `/boot/efi`
  et `/efi` restent toujours listés dans DONNÉES → Montages même sous 1 Gio ;
  les montages réseau sont interrogés à l'ouverture de l'infobulle, un montage
  qui ne répond pas en 2 s est omis). Sur la vue par défaut du widget de bureau, les montages
  tiennent deux par ligne en `utilisé/total`, sans le pourcentage, et l'unité
  suit la taille du montage : `/boot` affiche `200/1020 MiB`, pas `0/1 GiB`
  (les MiB s'arrondissent à la dizaine, les GiB et TiB restent entiers, et sous
  dix on garde une décimale) ; un montage en TiB dont l'usage arrondirait à
  zéro reste en GiB ; une paire de bureau ne garde que le dernier composant
  d'un montage imbriqué, comme `/…/efi` ou `/…/NAS` ;
  débits d'E/S, PSI et E/S par processus (étendu), le tableau de pression
  d'E/S plaçant 10s/60s/300s en trois colonnes et `some`/`full` en lignes.
  Dans l'infobulle de barre, les débits d'E/S et les valeurs d'usage s'alignent à droite sur une même
  colonne ; les valeurs utilisé/total (MiB/GiB) et les pourcentages d'usage
  sont arrondis à la dizaine — le segment de barre aussi, sa couleur de seuil
  gardant la valeur brute. Dans la barre, **DISQUE** avec **Valeur → E/S** est
  un seul segment **Unique** par défaut (la lettre minuscule `r`/`w` et le
  débit de la direction la plus active). Sans Unique, lectures et écritures ont
  chacune leur segment et leur infobulle (`DISK R` / `DISK W`, uniquement le
  débit, le graphe, la colonne disque et la colonne processus de cette
  direction), sur le modèle de NET ;
- **Réseau** : un graphe braille du débit des cinq dernières minutes (↓ + ↑,
  logarithmique par défaut, linéaire sur demande, la part montante empilée
  au-dessus et atténuée — ou, avec **Graphe NET → Miroir**, l'upload au-dessus de
  la ligne zéro (atténué comme dans l'empilé) et le download en dessous dans
  l'encre normale, avec une flèche ↑/↓ à droite et une échelle ±max propre à
  chaque moitié), débits et
  totaux de session (conservés d'un redémarrage du shell à l'autre, remis à
  zéro au reboot), adresses LAN et WAN, SSID, bande Wi-Fi et la latence vers la
  **passerelle locale** (à l'ouverture puis à chaque intervalle lent, dans
  l'infobulle de barre comme sur un widget de bureau ; aucun hôte externe).
  **Segment NET unique** (Réglages → Widgets de barre) replie les deux
  lectures de la barre en une seule : l'icône indique le Wi-Fi ou l'Ethernet
  et la valeur porte la flèche et le débit de la direction la plus active,
  et l'infobulle fusionnée propose le choix **Graphe NET** entre empilé et
  miroir ; sans Segment unique, chaque direction garde l'icône Wi-Fi/Ethernet,
  sa flèche `↓`/`↑` restant devant le débit, et son infobulle n'affiche que
  ses propres débit, graphe et colonne étendue de processus.
  Une sonde séparée, **Sonde de latence externe (ping.omacom.io)** dans Réglages →
  Données, désactivée par défaut, remplace cette ligne par un ping vers
  `ping.omacom.io` ;
  les cumuls
  suivent l'unité — dizaine en MiB, entier en GiB, une décimale sous dix ; la ligne est
  justifiée — `passerelle` à gauche, la valeur à droite). Sur la vue par
  défaut du widget
  de bureau, les deux directions partagent une ligne — `↓ 1,5M/s cum 20 MiB`
  à gauche, le montant à droite, en champs de largeur fixe pour qu'un
  débit qui passe en K/M/G ne redimensionne pas la pile — comme LAN / WAN et
  SSID / bande. Dans l'infobulle de barre, l'interface est un
  tableau à deux colonnes dans les deux vues : une entrée par ligne, le
  libellé au bord gauche et la valeur alignée à droite au bord droit ; les
  total de cum est aligné à droite au bord droit de son champ fixe. Les données étendues ajoutent l'IP Gateway, le nom de l'interface
  et la puissance Wi-Fi, ainsi qu'un ping de latence vers la passerelle locale
  (à l'ouverture puis à chaque intervalle lent tant que
  l'infobulle reste ouverte). L'adresse WAN et son drapeau sont optionnels :
  tant que **Adresse publique (ipinfo.io)** n'est pas activé dans Réglages →
  Données, la ligne WAN affiche `--` et tout le reste reste local. Le choix
  appartient au widget qui ouvre l'infobulle : une autre instance de barre ou
  de bureau avec la recherche coupée ne lance pas la requête et n'affiche pas
  une adresse WAN partagée ;
  Les données étendues affichent aussi un tableau **proc** du trafic TCP par
  processus (débits descendant et montant) à partir des compteurs de sockets
  `ss -tineH` et des inodes de sockets dans `/proc/<pid>/fd` ; un processus
  illisible utilise le libellé de son cgroup et l'uid est déduit de
  `user-<uid>.slice` / `user@<uid>.service` quand `ss` l'omet ; `< 1 KiB/s`
  marque un débit non nul sous 1 Kio/s et `--` une direction nulle ; UDP/QUIC
  n'est pas attribué ;

- **Capteurs** : un graphe braille du **capteur le plus chaud** — cadre
  absolu de 0 à 100 °C, étendu aux 10 °C suivants au-dessus de 100 °C et à la
  dizaine sous la lecture négative la plus froide, ou pic de la fenêtre
  (minimum 10 °C), les lectures sous zéro et au-dessus de 100 °C restant ainsi
  conservées et tracées sans bornage — puis tous les capteurs gardés dans les réglages et
  ventilateurs, du plus chaud au plus
  froid (dans l'infobulle de barre, le libellé reste au bord gauche et la
  lecture au bord droit du graphe ; un widget de bureau peut ne garder que les
  X plus chauds, voir Widgets de bureau, et apparie les lignes deux par ligne
  en tronquant les libellés longs — renommer le capteur dans les Réglages le
  raccourcit) ; une zone thermique qui recopie une lecture hwmon est le même
  capteur
  physique et n'apparaît qu'une fois, sous le nom hwmon que `sensors` affiche.
  Le capteur le plus chaud détecté alimente toujours le graphe même masqué ;
- **Puissance** : deux blocs, chacun avec son graphe braille des cinq
  dernières minutes en watts. Le bloc **batterie** (seulement si une batterie
  est détectée) trace le flux du pack — normal en décharge, atténué en charge
  — puis l'état, le temps restant et le temps sur batterie ou secteur ; le
  débit lissé sur 15 minutes, l'autonomie qu'il implique, la température,
  l'énergie max (le maximum que le pack contient à sa santé actuelle), les
  cycles et la santé sont étendus (le flux instantané est le dernier
  échantillon du graphe, pas une ligne à part). Quand le pack est au repos sur
  secteur (branché et pas en charge : seuil atteint, ou plein), les lignes
  dérivées du flux — temps restant, débit lissé, autonomie estimée — et le
  graphe sont omis, puisqu'ils n'afficheraient que `--` et une ligne plate ;
  restent l'état, le temps sur secteur et les mesures statiques. Sur le widget
  de bureau, la vue par défaut replie les lignes batterie en une seule :
  `Batt. depuis 8m (77%)` au bord gauche, `Autonomie  9h` au bord droit
  (ou `Pleine dans …` en charge, rien sur secteur). Le bloc **machine** (seulement là où la SMC
  expose ses rails) trace la consommation totale et liste le total et
  l'entrée chargeur. Étendu, il ajoute la luminosité de l'écran et du clavier
  sur une même ligne, en pourcentage du maximum propre à chaque périphérique (chemins trouvés une
  fois dans sysfs, puis relus toutes les cinq secondes sans processus) ; une
  machine sans pack ni rail SMC garde le bloc machine pour ces seules lumières.
  Aucun bloc n'est indispensable seul : un bureau sans
  batterie garde le bloc machine, un portable sans rail SMC garde le bloc
  batterie. Les libellés des rails sont comparés souplement (`System Power`,
  `Total Power`) : une SMC qui les nomme autrement est quand même lue ; si
  seule l'entrée chargeur existe, le bloc machine survit — son titre indique
  `machine (secteur)`, le total reste `--` et le segment affiche l'entrée
  chargeur plutôt que rien. Les deux chiffres du bloc machine partagent une
  ligne sur les deux surfaces : le widget de bureau les écarte jusqu'aux bords,
  l'infobulle de barre les cale sur la largeur du graphe ; la paire tient dans
  les deux vues, puisqu'elle n'ajoute aucune ligne étendue. L'infobulle de
  barre réserve sa largeur, donc un passage de 9,9 à 14,6 W ne la redimensionne
  plus. La valeur du titre
  du widget est alors la
  consommation machine (une décimale), avec repli sur le niveau de batterie
  seulement si aucun rail ne la mesure, puisque le niveau figure déjà dans le
  bloc batterie. Pendant que le pack se décharge ou se charge, le widget de
  bureau ne garde que le graphe batterie : l'en-tête machine reste, ses lignes
  restent appariées, mais son graphe s'efface jusqu'à ce que le pack soit au
  repos sur secteur (une machine sans batterie le garde toujours) 
  Lorsque la plateforme expose RAPL (`intel-rapl:0`), une ligne **Puissance CPU**
  apparaît dans PUISSANCE indépendamment des données étendues ; le wrap-around
  est géré et un rail illisible affiche `--` ;

- **Paquets** : paquets pacman explicites, total et hors dépôt (`-Qm`, les
  paquets AUR et construits à la main, étoilés), flatpak (utilisateur et
  système, runtimes compris), outils mise (configs utilisateur et système) et
  plugins Omarchy locaux (activés / installés ; les plugins livrés avec Omarchy
  ne comptent pas) — le segment de barre affiche le total des trois
  écosystèmes et des plugins, et
  son carton gagne une flèche vers le haut quand une mise à jour attend — puis
  les mises à jour en attente des trois écosystèmes — atténuées
  quand il n'y a rien à faire, un tiret quand la vérification n'a pas abouti —
  et la date de la dernière mise à jour que le widget Démarrage connaît déjà.
  Cette vérification a sa propre cadence horaire, et une transaction pacman
  déclenche aussi une nouvelle vérification et la mise à jour de la date dès
  que `pacman.log` se stabilise, au lieu d'attendre l'heure suivante. Le segment de barre peut
  attendre la première mise à jour en attente (**Seulement si une mise à jour
  attend** dans Réglages → Widgets de barre) : il reste masqué tant que les
  trois écosystèmes sont à jour. Un outil absent affiche un tiret ; le clic ne
  fait rien.
- **Uptime** : l'infobulle commence par la **Date actuelle**, puis liste
  l'ancienneté de l'installation, la date d'installation et la date de la
  dernière mise à jour des paquets, à l'identique dans l'infobulle de barre et
  sur le widget de bureau ; le temps depuis le démarrage est déjà affiché comme
  valeur du module. Les lignes n'ont plus de deux-points et les valeurs sont
  alignées à droite ;
- **GPU** : un graphe braille des cinq dernières minutes, utilisation (via
  `gpu_busy_percent`, ou calculée depuis le compteur AGX sur Apple Silicon),
  puissance et température (étendu ; sur Apple Silicon depuis `agx_stats`
  `temperature_raw` / `temperature_scale`), et détail de la mémoire GPU
  quand le noyau expose `gpu_memory`. L'utilisation est déjà portée par le
  graphe braille et la valeur de barre/titre ; quand le graphe n'est pas
  dessiné (graphique désactivé ou moins de deux échantillons), une ligne
  utilisation figure dans la section unique `données` en repli. Sinon cette
  section affiche les autres mesures GPU (puissance, température, VRAM,
  VRAM UMA et VRAM UMA max) dans un tableau à deux colonnes. La mémoire unifiée
  est la somme de `user_resident` et `kernel_resident`, avec `limit` comme
  maximum (ou `unreclaimable_limit` sur les noyaux qui renvoient `limit 0`,
  c'est-à-dire sans plafond). Avec plusieurs GPU, chaque carte reçoit
  son nom (depuis `pci.ids`) et ses lignes utilisation, température, puissance
  et VRAM, tandis que la barre, le graphe et les alertes gardent la carte à la
  plus grande VRAM. Les données étendues ajoutent un tableau **proc** par carte
  avec les principaux processus par usage des moteurs et mémoire (jusqu'à la
  limite Processus affichés, 10 par défaut) depuis
  `fdinfo` DRM (`drm-engine-*`, `drm-resident-*`, deltas de cycles conservés
  dans l'état privé) et `nvidia-smi pmon` pour NVIDIA. Les lectures et le
  collecteur par processus respectent le runtime PM (fenêtre partagée de
  500 ms, puis refroidissement `autosuspend_delay_ms + 1 s` ; une carte NVIDIA
  en veille n'est pas interrogée et n'a aucune ligne de processus, une carte
  en refroidissement garde ses lignes précédentes, et `nvidia-smi pmon` ne
  tourne que pour les cartes autorisées par le gate, à l'intérieur de la
  fenêtre partagée de lecture) ;
- **Charge** : un graphe braille des cinq dernières minutes dont l'échelle part
  de 0-100 %, passe à 120 % quand la charge atteint 100 %, puis à 150 % quand
  elle atteint 120 %, sans jamais redescendre ni dépasser 150 % ; le bloc de
  données utilise les colonnes centrées du tableau de pression : 1 min, 5 min
  et 15 min en en-têtes, puis chaque moyenne de charge et son pourcentage
  normalisé CPU sur une même ligne (`0.2 → 2%`). Les données étendues (**Charge** dans Réglages → Infobulles de barre /
  Widgets de bureau → Données étendues) ajoutent sous le graphe les moyennes
  PSI « some » (partiel) CPU, RAM et disque, puis les moyennes « full »
  (complet) RAM et disque — le CPU n'a pas de ligne `full` ; les libellés
  restent au bord gauche et les trois fenêtres forment un bloc centré.
  Réglages → Infobulles de barre / Widgets de bureau → **Autres mesures dans
  CHARGE** ajoute des mesures instantanées indépendantes à une section
  **Autres mesures** au bas du widget :
  utilisation CPU et GPU, pourcentage de RAM utilisée, pourcentage de swap
  utilisé (un tiret sans swap), chacun suivi entre parenthèses du pic de la
  fenêtre d'historique gardée et de son ancienneté (`max 45% il y a 3min`,
  `à l'instant` quand le dernier échantillon est le pic lui-même), débit
  lecture/écriture disque dans des champs à largeur fixe, pour que la ligne
  ne bouge pas quand
  les débits changent, et les nombres globaux de tâches et de threads (lus
  dans l'instantané des processus, que cet interrupteur réveille à
  l'intervalle lent pendant que la bulle est ouverte ; les threads noyau sont
  exclus, comme dans la vue par défaut de htop), et les compteurs Tasks et
  Threads portent aussi le pic de cette fenêtre d'historique des instantanés
  et son ancienneté (`134 (max 150 3min ago)`). Si un exécutable optionnel
  `psim` est dans le PATH, les libellés et valeurs CPU, RAM, Tasks et Threads
  (et la ligne `kernel` du CPU en données étendues) sont des liens dans les
  infobulles de barre figées et épinglées qui lancent des commandes `psim`
  fixes via un script dédié ; les bulles de bureau restent sans liens. Puis
  les cinq processus les
  plus gourmands en CPU et en RAM, chacun avec le même tableau PID / Processus
  / CPU (ou RAM) / Utilisateur que les infobulles CPU et RAM — une ligne par
  PID, colonne PID étroite et alignée à gauche et en-tête — chaque liste derrière son interrupteur
  (toutes désactivées par défaut). **Stats dans CHARGE** ajoute une section pour les modules dont l'historique
  est gardé : CHARGE, CPU, RAM, TEMP (libellé `Temp`), GPU et PUISSANCE, dans
  cet ordre sur le graphe. **Affichage des stats** choisit **Graphe** (par
  défaut, intitulé **trends**) ou **Tableau** (moyennes glissantes par minute ;
  chaque tranche est une fenêtre glissante de 60 s se terminant à l'instant
  présent, donc chaque nouvel échantillon décale les tranches d'un cran). Le
  graphe trace une ligne par métrique — aux couleurs de la palette du thème,
  auto-échelonnée sur sa courbe lissée par paquets pour que les minuscules
  libellés min/max à gauche correspondent à la ligne tracée — avec la dernière
  moyenne par minute à droite, une largeur fixe libellé/graphe/valeur, six
  ticks façon braille sous la grille et seuls `-Nm` / `0` en libellés de l'axe
  du temps. Le tableau va de `-1m` à `-5m`/`-10m`/`-15m` selon la fenêtre
  d'historique. L'interrupteur n'est activable que si au moins un de ces
  modules existe et ne liste que ceux-là (désactivé par défaut) ;
  **Alertes** :
  résumé court, ou liste des alertes (unités en échec, zombies avec leur
  parent, disque/RAM/CPU/charge au-delà de leurs seuils, santé de la batterie
  sous le sien).

Données étendues ajoute les fréquences et PSI CPU,
les E/S disque et par processus, les détails swap/zram/zswap, la puissance et
la bande Wi-Fi, les IP Gateway et WAN (avec leur drapeau), le ping de
latence NET, la puissance et la température GPU, et la puissance du pack, sa
température, ses cycles et sa santé.

La petite valeur « htop » de l'infobulle RAM applique la définition d'htop
pour estimer la mémoire utilisée (MemTotal - MemFree - Buffers - Cache +
Shmem). La 1ère colonne de la ligne « Utilisée » est déduite de l'estimation
MemAvailable du noyau : MemTotal - MemAvailable (comme l'outil cli free).

## Graphes

Neuf infobulles s'ouvrent sur l'historique en braille de la fenêtre choisie
dans DONNÉES (cinq minutes par défaut, 10 ou 15 dans **Fenêtre d'historique**) :
un échantillon par tick rapide, 150 au rythme par défaut de 2 s et à la
fenêtre de 5 minutes (300 à 1 s). Tous les graphes font la même largeur
(250 px avec la police par défaut, 36
caractères), centrés dans leur infobulle, donc la même fenêtre se lit pareil
partout. L'échelle commence au bord gauche du bloc et le pic de la fenêtre,
précédé de `max`, se termine au bord droit ; l'un comme l'autre peut déborder
sur le tracé si le libellé est long ; une règle sous chaque graphe marque la
fenêtre en cinq pas égaux, extrémités comprises ; les libellés `-5m` (ou
`-10m`/`-15m` selon la fenêtre) et `0` vont aux bords du bloc, dans des marges
que chaque bloc de graphe réserve, avec une cellule avant le premier tick pour
que le `m` ne le touche jamais. Un libellé de 10 ou 15 minutes fait une
cellule de plus, donc le bloc s'élargit de deux cellules (une par marge) ;
les infobulles de barre et les bulles de bureau dessinent ainsi la même règle,
jamais une plus courte parce que la bulle est plus étroite. Les deux sont atténués comme
le texte secondaire. La flèche du titre de section compare la dernière minute à
la minute précédente : `→` stable, `↗`/`↘` dès que l'écart atteint 10 % de la
plus grande moyenne, `↑`/`↓` dès 50 %, les flèches droites marquant un
mouvement rapide. Les graphes de débit (NET, DISK) restent stables sous
1000 KiB/s : au repos, les pourcentages ne suivraient que le bruit.

Les graphes peuvent être désactivés, et leur échelle choisie, dans
**Réglages → Infobulles de barre** et **Réglages → Widgets de bureau** (une
paire chacun ; les graphes de débit NET et DISK y choisissent chacun
logarithmique ou linéaire séparément, par surface). Le graphe en lignes
**trends** de CHARGE est un graphe à part, en rectangles simples : sa propre
échelle automatique par métrique, ses libellés min/max à gauche, la dernière
moyenne par minute à droite et des ticks façon braille sur l'axe du temps.

Les historiques sont conservés dans `~/.local/state/yassm/history.json` :
un redémarrage du shell ne les vide plus. Le fichier note le démarrage auquel
il appartient, donc un redémarrage de la machine repart sur des graphes vides
au lieu de dessiner des minutes où la machine était éteinte. Le même dossier privé contient
l'historique des alertes (`alerts.log`), les totaux de session réseau
(`net-session`) et les dates d'état de la batterie (`power`) ; `flock` protège
le journal des alertes quand deux écrans écrivent en même temps.

| Infobulle | Séries | Échelle | Couleur |
| --- | --- | --- | --- |
| CPU, RAM, swap, GPU | une | absolue 0-100 %, ou pic de la fenêtre | normale |
| Charge | une | paliers collants 100 %, puis 120 %, puis 150 % quand la charge atteint le plafond courant (ne redescend jamais) | normale |
| Capteurs | capteur le plus chaud | cadre 0–100 °C (étendu au-dessus de 100 °C et sous 0 °C au besoin), ou le pic (minimum 10 °C) | normale |
| Disque | lectures + écritures | logarithmique de 64 Kio/s à la puissance de deux suivante (défaut), ou linéaire | lectures normales, écritures empilées au-dessus, atténuées |
| Réseau | descendant + montant | logarithmique (défaut) ou linéaire | descendant normal, montant empilé au-dessus, atténué |
| Puissance (batterie) | flux en watts | pic de la fenêtre | décharge normale, charge atténuée |
| Puissance (machine) | consommation en watts (entrée chargeur à défaut de rail total) | pic de la fenêtre | normale |

Les graphes de débit sont logarithmiques par défaut parce qu'un débit n'a pas
de sens en 0-100 % : en linéaire, une seule rafale écrase le reste de la
fenêtre de trafic de fond en une ligne. Le réglage laisse le linéaire
disponible par surface : chaque Kio/s y prend la même hauteur, mais le plafond
garde l'échelle logarithmique (128, 256, 512 Kio/s, 1 Mio/s…), donc l'axe ne
bouge qu'au doublement du trafic. Les pourcentages gardent une échelle
linéaire, où la hauteur se lit comme la valeur.

## Choix de conception

| Choix | Pourquoi |
| --- | --- |
| Un seul échantillonneur pour tout le shell | les configurations multi-écrans partagent les lectures `/proc` et les timers |
| Échantillonnage selon la collecte | décocher une source dans Données arrête ses lectures et ses timers ; masquer un segment de barre non |
| Aucun processus résident | chaque auxiliaire est un script éphémère encadré par `timeout` |
| Colonnes fixes dans les infobulles | les valeurs ne bougent pas, le widget ne tremble pas |
| Une fenêtre d'historique (5, 10 ou 15 min), une largeur fixe | la même fenêtre partout, et pas de défilement dans un widget |
| Échelles linéaires pour les pourcentages, logarithmiques pour les débits | 47 % se lit 47 %, et un fond de 500 Kio/s reste visible sous une rafale |
| De la couleur seulement là où elle signifie quelque chose | les seuils colorent la barre ; dans les graphes, l'atténué marque la direction secondaire |
| Les réglages restent dans `shell.json` | un seul fichier que le shell possède |

## Couleurs

![Les éléments thémables d'une infobulle et leurs noms de rôle](docs/media/theme-legend-fr.png)

*Chaque type d'une infobulle prend un jeton de thème et une opacité dans
Réglages → THÈME. La surface bureau a les mêmes rôles ; la surface barre y
ajoute ses icônes, son texte, ses chiffres, ses boîtes et sa bordure.*

Les chiffres portent l'accent du thème quand **Chiffres en accent** est coché
pour la surface — un interrupteur dans THÈME → Thème des infobulles de barre,
un dans THÈME → Thème des widgets de bureau — et une ligne atténuée ou estompée
garde son retrait. Le rôle **Graphe braille** pointe par défaut sur le jeton
**Accent** (opacité 100) ; modifiez-le dans THÈME pour recolorer les graphes
braille. Le même interrupteur couvre les valeurs de la barre ; là,
**Couleurs adaptatives** est une liste déroulante qui vaut **Désactivé** par
défaut (y compris à l'installation et après Réinitialiser tous les réglages).
Elle choisit quelles parties d'un widget de barre suivent les seuils et les
états : **Valeur** (les chiffres), **Icône** (les glyphes), **Texte** (les
libellés), **Bordure** (les cadres des widgets) ou **Tout** (les quatre
ensemble). Un **Délai** en secondes peut exiger que le seuil ou l'état tienne
avant que la couleur adaptative change (`0` change immédiatement). Les seuils
s'appliquent à la valeur arrondie affichée (Vert est décoché par défaut,
cochez-le pour activer les plages vertes) :

| Module | Normale | Verte | Orange | Rouge |
| --- | --- | --- | --- | --- |
| CPU, RAM, swap, GPU | < 10 % | 10–49 % | 50–74 % | ≥ 75 % |
| Disque | < 20 % | 20–74 % | 75–94 % | ≥ 95 % |
| Charge | < 10 % | 10–49 % | 50–99 % | ≥ 100 % |
| Réseau | < 10 KiB/s | 10–999 KiB/s | 1000–9999 KiB/s | ≥ 10000 KiB/s |
| Puissance (batterie) | ≥ 50 % | 25–49 % | 11–24 % | ≤ 10 % |
| Capteurs | < 40 °C | 40–59 °C | 60–79 °C | ≥ 80 °C |
| Paquets | normale | — | — | une mise à jour attend |

Le segment puissance suit une logique inversée : plus la batterie baisse, plus la couleur
est alarmante. Les seuils sont modifiables par famille dans les Réglages, et
les cases **Vert**, **Orange** et **Rouge** au-dessus du tableau désactivent
une couleur pour toutes les familles ; les valeurs gardent la couleur normale
de la barre (ou la couleur active précédente) jusqu'au seuil actif suivant.
Quand Couleurs adaptatives est actif pour une partie, les parties choisies
prennent la couleur de seuil ou d'alerte et les autres gardent leur couleur de
rôle ; les icônes colorent aussi la batterie en vert sur secteur et Alertes
selon la gravité, tandis que Réseau hors ligne reste rouge dans tous les modes.

La barre garde aussi sa propre encre. Un rôle THÈME laissé sur **Défaut** — et le
jeton **Texte** — prend l'avant-plan de la barre : la couleur du thème sur une barre
opaque ou vitrée, et le noir ou le blanc choisi par le shell face au fond d'écran
quand la barre est transparente. Cela vaut quel que soit le réglage
**Couleurs adaptatives** : icônes, chiffres, libellés et boîtes des widgets
restent lisibles sur n'importe quel fond ; un jeton choisi (Accent, Vert, …)
garde la main. Quand Couleurs adaptatives est actif pour une partie, les seuils
colorent les éléments qui en matchent un tandis que les chiffres non concernés
suivent le rôle **Chiffres** (l'encre de la barre par défaut). Les infobulles de
barre et les widgets de bureau ne changent pas : leur Défaut reste la couleur du
thème.

## Alertes

Le module reste masqué tant que tout va bien : unité systemd en échec, zombie
plus vieux que la durée d'alerte, racine, RAM, CPU ou charge au-delà de son
seuil, ou santé de la batterie en dessous du sien — une fois la condition tenue
pendant cette durée. Réglages → Widgets de barre → **Alertes** règle les cinq
seuils et la durée (qui est aussi l'âge minimum des zombies) : les défauts sont
95 % (disque, RAM, CPU, charge), 20 % de santé et 60 s, et 0 s déclenche
immédiatement. Le seuil de charge va de 0 à 200 %, la charge normalisée
dépassant 100 % sur une machine surchargée. Son icône et sa valeur donnent la gravité, l'infobulle en
liste la cause et rappelle le délai d'alerte utilisé. Il apparaît aussi
lorsqu'un **outil requis** manque, même si Alertes est désactivé.

## Réglages

Ouvrez les Réglages (clic droit par défaut ; voir **Clics**). Le panneau a
quatre groupes, ouverts un à la fois, chacun avec ses sous-sections repliables
quand c'est utile :

- **Données** : cocher les sources à échantillonner, sur trois colonnes ;
  cocher une source lance son échantillonnage, qu'un widget la consomme ou
  non. La décocher masque son segment de barre et son widget de bureau
  jusqu'à ce qu'elle soit recochée, en conservant leur ordre et leur coin.
  Puis les données étendues des infobulles de barre et des widgets de
  bureau ; une paire Graphiques / Échelle par surface, avec des choix séparés
  **Échelle réseau** et **Échelle disque** (logarithmique ou linéaire) sur
  chacune, plus un interrupteur **Adresse publique (ipinfo.io)**,
  désactivé par défaut, seul chemin vers la requête WAN, et un interrupteur
  **Sonde de latence externe (ping.omacom.io)**, également désactivé par défaut,
  qui remplace la latence de la passerelle par un ping externe ; plus
  **Capteurs** (un
  interrupteur par capteur de température et par ventilateur détecté, un
  interrupteur maître « Tout afficher » et un crayon pour
  renommer ; le crayon garde sa colonne sur chaque ligne, donc toutes les
  boîtes ont la même largeur ; c'est le libellé qui compte, donc un
  périphérique qui revient sous
  un autre chemin hwmon reste masqué), **Montages** (les lignes listées dans l'infobulle Disque ; `/`
  est toujours actif et le seul coché par défaut ; `/boot`, `/boot/efi` et
  `/efi` restent toujours listés même sous 1 Gio), **Intervalles**
  (échantillonnage rapide 1–5 s, lent 5–30 s, et la **Fenêtre d'historique**
  gardée par les graphes : 5, 10 ou 15 min), **Décompte CPU** (CPU global
  et CPU des processus choisissent chacun **Par machine** ou **Par cœur** ;
  le CPU global est Par machine par défaut, le CPU des processus Par cœur) et
  **Enregistreur** (flux `CSV.zst` long terme opt-in sous
  `~/.local/state/yassm/recorder/`, indépendants des modules affichés, avec
  rétention par jours et taille ; nécessite `zstd`) ;
- **Widgets de barre** : les consommateurs de la barre, avec poignée pour
  l'ordre, croix pour retirer et + pour ajouter (une installation neuve démarre
  minimaliste : infobulles désactivées, Réglages sans cadre ni libellé, puis
  CHARGE, CPU, RAM et NET avec icône, libellé et valeur ; seules ces quatre
  sources de données sont cochées par défaut, les autres modules et sources
  restent désactivés jusqu'à activation) (dont **Tout ajouter** pour
  ajouter tous les modules manquants, et un glyphe **Réglages** réservé à la
  barre, installé par défaut, dont le clic ouvre ce panneau, dont le survol
  affiche la version de YASSM et **Enregistreur ON/OFF**, et dont les options
  repliées ajoutent **Double-clic : afficher les widgets de bureau**,
  désactivée par défaut, qui affiche les widgets de bureau au double-clic
  tandis qu'un clic simple ouvre toujours les réglages après la fenêtre de
  double-clic) ; chaque ligne de
  module porte aussi les bascules **Texte** (nom court du module, activée par
  défaut sur les modules du démarrage minimaliste), **Icône** (glyphe du module, activée par défaut), **Valeur** (la
  mesure, activée par défaut ; au moins un de Texte/Icône/Valeur reste actif)
  et **Cadre** (bordure, activée par défaut sauf pour Réglages et Alertes) ;
  chaque ligne sauf Réglages et Alertes ouvre un sous-menu replié — Paquets
  porte son choix **Valeur** et l'option de mise à jour en attente, DISQUE
  porte son choix **Valeur** (usage disque, par défaut, ou E/S) et **Unique**
  pour les segments E/S (un seul segment fusionné, activé par défaut), NET
  ajoute **Unique** (un seul segment de débit fusionné, activé par défaut), et les
  autres widgets portent **Affichage conditionnel** avec **Si Valeur** `<`/`>`
  et un seuil, plus un **Délai** en secondes (`0` l'affiche tout de suite ;
  une valeur plus grande attend que le critère tienne pendant ce temps) ; LOAD
  propose aussi sa **Valeur** dans la barre (**Relative (%)**, par défaut, ou
  **Absolue**, la charge sur 1 minute) ; le préréglage **Clics** ajoute
  **Afficher les widgets de bureau** (ferme l'infobulle de la barre, garde les
  widgets affichés lors d'un nouveau clic et amène l'écran cible sur son
  premier espace autorisé quand ils sont limités à d'autres espaces, tout en
  restant sur l'espace courant s'ils sont autorisés partout ; sans effet s'il
  n'y a aucun widget de bureau) ; **Autres mesures dans CHARGE** ajoute
  **Unités systemd** (services et minuteurs actifs/en cours pour le système et
  `systemctl --user` ; un compteur illisible affiche `--` plutôt que `0` ; de
  petits libellés `user` surmontent les compteurs
  utilisateur entre parenthèses, et dans une infobulle figée et épinglée de
  barre un clic sur un compteur système ou utilisateur liste les unités de
  cette portée, de ce type et de cet état actif/en cours (les bulles de bureau
  restent sans liens) ;
  une infobulle épinglée garde son widget conditionnel visible même quand le
  critère ne correspond plus, jusqu'au dépinage
  (Alertes n'apparaît déjà que lorsqu'une alerte est active) ;
  puis couleurs (Couleurs adaptatives est une liste déroulante sur Désactivé
  par défaut ; choisissez Valeur, Icône, Texte, Bordure ou Tout, avec un **Délai** en secondes facultatif), fond des widgets, et le sous-menu **Affichage**
  (bordure des cadres, rayon des coins, espace entre les widgets et espace
  entre le libellé et la valeur), puis les sous-sections **Clics** et
  **Seuils** (Seuils couvre utilisation, disque, charge, réseau, la batterie et
  température ; il reste visible quel que soit **Couleurs adaptatives**) ;
- **Infobulles de barre** : **Afficher les infobulles** est l'interrupteur
  général des infobulles de survol et épinglées de la barre ; désactivé, les
  métriques réservées aux infobulles s'arrêtent, les widgets de bureau gardant
  leurs bulles et les mesures nécessaires s'ils sont configurés. Les modules
  présents dans la barre se déplient individuellement pour leurs propres options — affichage des cœurs CPU,
  processus/stats/top listes/autres mesures de CHARGE, SWAP dans RAM, masque
  d'adresses et graphe/échelle NET, graphe/échelle DISK, capteurs affichés et
  données étendues par module. Les sous-sections repliées **Processus**,
  **Graphiques** (afficher le graphique, hauteur, échelle) et **Bulle** (icône
  et valeur dans le titre, séparateurs de sections, compact) regroupent les
  réglages communs ;
- **Widgets de bureau** : **Placement** replié (écran, espaces de travail,
  empilement, marge, espacement), la liste des widgets avec poignée de
  glissement, suppression, coin et panneau d'options replié par widget, puis
  les sous-sections repliées **Bulle** (titre texte/logo, séparateurs de
  sections, compact) et **Graphiques** (afficher le graphique, hauteur,
  échelle) ; les options propres à un module (affichage des cœurs CPU,
  processus/autres mesures/stats/top listes de CHARGE, SWAP dans RAM, masque
  et graphe/échelle NET, graphe/échelle DISK, capteurs affichés, valeur des
  paquets et données étendues par module) sont sous leur widget.

Les préférences sont stockées dans `~/.config/omarchy/shell.json`. Double-cliquez
sur la valeur d'un curseur pour la saisir : Entrée (ou la sortie du champ) valide,
Échap annule, la valeur est bornée à la plage du curseur et un curseur dont le pas
n'est pas 1 l'arrondit au pas le plus proche. Une
poignée en haut du panneau permet de le déplacer ; la position revient à sa
place à la réouverture.

**Exporter les réglages**, **Importer les réglages** et **Réinitialiser tous
les réglages** sont en haut à droite du panneau. L'export écrit l'entrée du
plugin dans un fichier JSON choisi dans un sélecteur de fichier intégré au
panneau et thémé (liste de dossiers, champ chemin, champ Nom, filtre JSON) et
demande confirmation avant d'écraser un fichier existant ; l'import utilise le
même sélecteur, valide le fichier et demande confirmation avant de remplacer
quoi que ce soit. L'import n'exécute jamais une commande de
clic : celles du fichier sont listées et ignorées sauf confirmation séparée.
Chaque valeur est vérifiée contre son réglage : les nombres sont ramenés dans
leurs bornes, les choix inconnus et les mauvais types sont ignorés, les cartes
et listes imbriquées sont filtrées, et les clés de prototype n'atteignent
jamais les réglages. Une clé que cette version ne connaît pas est quand même
importée telle quelle, pour qu'un export d'une version plus récente garde ses
réglages ; la confirmation et le dialogue final indiquent combien de valeurs
ont été ajustées, ignorées ou filtrées. Les deux chemins sont limités à un
fichier régulier de 256 Kio, et l'import n'exécute jamais ce qu'il lit.
**Réinitialiser tous les réglages** demande confirmation puis réduit l'entrée
du plugin dans `shell.json` à son id, ce qui remet toutes les options par
défaut (y compris les clés inconnues ou anciennes). Les confirmations, erreurs
et avis sont dessinés dans le panneau avec le thème Omarchy actif au lieu de
fenêtres zenity externes.

### Ouvrir les réglages

Le panneau s'ouvre par un clic sur un module (droit par défaut), et par trois
lanceurs :

- **CLI** : lancez une fois `scripts/install-open-settings.sh` pour installer
  `~/.local/bin/yassm-settings` ; ensuite `yassm-settings` ouvre le panneau.
  L'appel brut est `omarchy-shell io.github.jotenakis2.yassm open`.
- **Bureau** : le même installateur écrit
  `~/.local/share/applications/yassm-settings.desktop` et l'icône YASSM, donc
  le panneau apparaît dans le lanceur d'applications.
- **Raccourci** : ajoutez l'exemple de
  [`docs/examples/yassm-open-settings.lua`](docs/examples/yassm-open-settings.lua)
  à `~/.config/hypr/bindings.lua` ; il lie `SUPER + SHIFT + S` au panneau.
  L'installateur ne modifie jamais votre configuration Hyprland.

### Fenêtres flottantes

YASSM laisse les règles de fenêtres à vous. Il ouvre ses fenêtres d'aide
(commande personnalisée, rapport capteurs, rapport d'alertes, btop, htop) comme
n'importe quelle application et n'écrit pas dans `~/.config/hypr` ; dimensionnez
ou rendez-les flottantes avec vos propres règles Hyprland. Un exemple est dans
[`docs/examples/yassm-windows.lua`](docs/examples/yassm-windows.lua) : copiez-le
dans `~/.config/hypr/yassm-windows.lua` et ajoutez
`require("hypr.yassm-windows")` une fois dans `hyprland.lua`. Le plugin ne copie,
ne lit et ne remplace jamais ce fichier.

## Performances

YASSM est optimisé pour rester léger : environ **0,07 % de la machine** au
rafraîchissement par défaut (2 s), aucun processus résident, et décocher une
source dans Données arrête son échantillonnage. Mesures :
[performance-fr.md](performance-fr.md).

## Prérequis

Omarchy 4.5+, `bash`, `python3`, `awk`, coreutils, `findmnt`, `ps` et `systemd`. En option :
`btop` ou `htop` (cible du clic gauche), `ip` (adresses réseau), `curl`
uniquement pour la recherche WAN optionnelle (adresse publique et drapeau),
`iw` ou `nmcli` (détails Wi-Fi), `ping` (latence NET), `nvidia-smi` (GPU NVIDIA),
`less` (rapport des alertes), `sensors` (rapport des capteurs), `grc`
(couleurs du rapport des capteurs), `ss` (trafic TCP par processus dans NET
étendu), `zstd` (enregistreur long terme), UPower et NetworkManager (batterie
et SSID). Un outil optionnel manquant masque simplement le champ correspondant.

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
