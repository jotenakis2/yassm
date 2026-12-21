# YASSM — Performances

[English](performance.md) | **Français**

YASSM est un widget de barre : il doit rester aussi discret dans `top` qu'à
l'écran. Cette page documente la méthode de mesure, le coût réel et les choix
qui l'expliquent.

Toutes les valeurs ci-dessous ont été relevées sur la machine de référence, au
repos, sans tooltip ouvert, écran de veille et verrouillage désactivés.

| | |
| --- | --- |
| Machine | Apple M2 Pro, 12 cœurs (aarch64) |
| OS | Omarchy 4.0.3 |
| Shell | Quickshell 0.3.2 |
| Noyau | 7.1.12 |
| YASSM | 1.21.x |

Les chiffres ci-dessous ont été relevés sur cette machine avec YASSM 1.21.x.
La version 2.0.0 demande Omarchy 4.5+ et garde la même cadence rapide/lente ;
les piles de bureau n'ajoutent aucun échantillonneur, seulement une
reconstruction du contenu par pile visible et par tick rapide. Les valeurs au
repos supposent la configuration par défaut, toutes les sources cochées, comme
lors de la mesure d'origine.

## En bref

- **Aucun processus résident.** Chaque script auxiliaire est éphémère.
- **Surcoût ≈ 0,8 point d'un cœur** (≈ 0,07 % de la capacité 12 cœurs de la
  machine) au point de mesure à 1 s, et ≈ 0,4 point à 5 s ; le refresh par
  défaut est désormais 2 s, ce qui réduit la boucle de mise à jour à peu près
  proportionnellement.
- **Coût absolu de YASSM activé** ≈ 1,4 point d'un cœur (≈ 0,12 % de la
  machine), dont l'essentiel est la mise à jour de la barre elle-même.
- **~13 lancements de scripts par minute** au repos avec l'échantillonnage
  lent par défaut à 10 s (température et disque), plus une vérification des
  alertes par minute ; la fréquence Wi-Fi et la fréquence CPU ne tournent que
  pendant leur tooltip ; pendant le survol du tooltip CPU, elle tourne au tick **Fast**.
- **Les E/S par processus ne tournent que lorsque le tooltip DISK est
  ouvert** (données étendues) : 13 ms par échantillon pour ≈120 processus
  lisibles, à chaque tick rapide, et rien une fois l'infobulle fermée. Les
  tableaux de processus CPU et RAM suivent la même cadence tant que leur
  infobulle est ouverte.
- **Les nouveaux collecteurs sont à la demande ou opt-in.** Le NET par
  processus (`net-procs.py`, ≈ 52 ms par passage) ne tourne que lorsque NET
  étendu est ouvert ; le GPU par processus (`gpu-procs.py`, ≈ 55 ms par
  passage) seulement lorsque GPU étendu est ouvert ; l'enregistreur long terme
  est désactivé par défaut et ne tourne que s'il est activé. Les lectures GPU
  et le collecteur GPU par processus suivent le runtime PM et sautent une
  carte en veille, donc ne réveillent pas un GPU endormi ; une carte endormie
  n'a aucune ligne de processus, et une carte en refroidissement garde ses
  lignes précédentes.
- **Aucun polling batterie** : UPower et NetworkManager sont événementiels via
  D-Bus ; seul le nombre de cycles est relu une fois par heure.

## Comment c'est mesuré

### Processus du shell

Le CPU est la somme du temps d'exécution de **tous** les threads du processus
`quickshell`, lu dans `/proc/<pid>/task/*/schedstat` (nanosecondes) — pas
seulement le thread principal, et pas l'échantillonnage de `top`. Les réveils
sont la somme de `voluntary_ctxt_switches` et `nonvoluntary_ctxt_switches`
dans `/proc/<pid>/status`.

Chaque état a été mesuré sur deux fenêtres de 90–120 s, en alternance A/B,
puis moyenné. L'alternance est importante : le shell fait aussi tourner
d'autres plugins et la machine a une activité de fond, donc une fenêtre isolée
dérive de quelques dixièmes de point.

```bash
pid=$(pgrep -x quickshell | head -1)
sum=0
for f in /proc/$pid/task/*/schedstat; do read -r v _ <"$f"; sum=$((sum + v)); done
echo "$sum"   # relire après N secondes : CPU% = delta / (N * 1e9) * 100
```

### Scripts

Chaque script a été exécuté 10 fois et son **temps CPU enfant** (user +
system) additionné avec `os.times()` de Python, plus précis que le temps réel
pour des processus très courts. Le temps réel a été recoupé avec `hyperfine`.

```python
import os, subprocess
u = s = 0.0
for _ in range(10):
    before = os.times()
    subprocess.run(["./temperature.sh"], stdout=subprocess.DEVNULL)
    after = os.times()
    u += after.children_user - before.children_user
    s += after.children_system - before.children_system
print((u + s) / 10 * 1000, "ms CPU/exécution")
```

## Surcoût du shell

| Scénario | CPU `quickshell` (1 cœur) | Réveils / min |
| --- | --- | --- |
| Sans YASSM | 0,60 % | ~1 120 |
| Avec YASSM, refresh 1 s | 1,20 % | ~1 950 |
| Avec YASSM, refresh 5 s | 0,80 % | ~1 680 |
| **Surcoût à 1 s** | **+0,60 point** | **+830** |
| **Surcoût à 5 s** | **+0,20 point** | **+560** |

Le surcoût représente **0,05 % de la capacité totale** de la machine à 1 s
(0,60 point d'un cœur sur 12) et **0,017 %** à 5 s. Pour situer, l'empreinte
absolue de YASSM activé est de 1,20 % d'un cœur, soit 0,10 % de la machine.
Ces chiffres ont été mesurés à 1 s ; le refresh par défaut est désormais 2 s
(Échantillonnage rapide, 1–5 s), où la boucle de mise à jour coûte moins,
à peu près proportionnellement.

Le coût est dominé par la boucle de la barre — quatre lectures `/proc`, mises
à jour de bindings et mise en page du texte des modules visibles — cadencée
par le curseur **Échantillonnage rapide** (1–5 s, défaut 2 s). C'est pourquoi
le curseur a un effet aussi net : à 5 s, le shell baisse d'un tiers par
rapport à la mesure à 1 s.

Les réveils suivent la même courbe : +830/min à 1 s (≈ 14/s), +560/min à 5 s.

## Coût des scripts

Au repos (aucun tooltip), machine de référence :

| Script | CPU / exécution | Fréquence | CPU / minute |
| --- | --- | --- | --- |
| `temperature.sh` (températures + ventilateurs) | 18 ms | 6×/min | 108 ms |
| `alerts.sh` (systemd + zombies) | 21 ms | 1×/min | 21 ms |
| `findmnt` (systèmes de fichiers locaux) | 1 ms | 6×/min | 6 ms |
| Cycles batterie (`sysfs`) | < 1 ms | 1×/h | < 0,1 ms |
| **Total** | | | **≈ 135 ms/min** |

≈ 135 ms de CPU par minute, soit **0,23 % d'un cœur** (0,019 % de la machine).
Les paquets et mises à jour ne font pas partie de ce total au repos : ils ne
tournent que tant qu’une surface Paquets est affichée ou survolée. Aucun de
ces processus ne survit entre deux exécutions.

À la demande uniquement :

| Action | Coût | Quand |
| --- | --- | --- |
| `proc-snapshot.sh` | ~15 ms | tooltip CPU ouvert, à la cadence de la barre (lignes stat + table des propriétaires) |
| `cpu-freq.sh` | 5 ms | tooltip CPU ou batterie ouvert, Fast (fréquences + puissance système) |
| `/sys/class/drm/*/device/gpu_memory` | < 1 ms | tooltip GPU ouvert, lent |
| `/sys/class/drm/*/device/agx_stats` | < 1 ms | source GPU cochée, Fast (Apple Silicon) |
| `ps -eo … rss` | ~13 ms | tooltip RAM ouvert, à la cadence de la barre |
| `disk-io.sh` | 12 ms | tooltip DISK ouvert, à la cadence de la barre |
| `detect-gpu.sh` | < 5 ms | toutes les 60 s tant que la source GPU est active (revérifie la topologie des cartes) |
| `disk-devices.sh` | < 1 ms | une fois/démarrage quand la source DISK est active |
| `net-procs.py` | ~52 ms | tooltip NET étendu ouvert, chauffe 250 ms puis cadence de la barre |
| `gpu-procs.py` | ~55 ms | tooltip GPU étendu ouvert, chauffe 250 ms puis cadence de la barre ; suit le gate runtime PM (une carte endormie n'a aucune ligne, une carte en refroidissement garde ses lignes précédentes) |
| `record-write.sh` | ajout zstd borné | seulement tant que l'enregistreur opt-in est actif (flux rapide/30 s) |
| `ip -4 -o addr` | 1 ms | à chaque ouverture du tooltip NET |
| `wifi-freq.sh` | 9 ms | tooltip NET ouvert, Fast (sans fil) |
| `/proc/net/wireless` | < 1 ms | tooltip NET ouvert, Fast (sans fil) |
| `curl https://ipinfo.io/json` | une requête HTTPS, plafonnée à 4 Kio | uniquement si **Adresse publique (ipinfo.io)** est activé ; tooltip NET ouvert, cache 5 min ou changement de lien |
| `ping` la passerelle | un paquet | tooltip NET ouvert, à l'intervalle lent |
| `ping ping.omacom.io` | un paquet | uniquement si **Sonde de latence externe (ping.omacom.io)** est activé ; même cadence |
| `system-age.sh` | 12 ms | au premier contenu Uptime (infobulle de barre ou bulle de bureau ; dates d'installation et de dernière mise à jour), relancé après une transaction pacman |
| `packages.sh` | 150 ms | tick lent, seulement tant qu’un segment, une bulle desktop ou un survol Paquets le consomme (surtout `mise`) |
| `updates.sh` | ~1 s (téléchargement d'une base miroir quand elle a changé ; jusqu'à 30 s avec un cache de registre `mise` froid, budget mural total de 45 s) | toutes les heures, seulement tant qu’une surface Paquets est affichée ou survolée |
| `deps.sh` | 3 ms | au premier besoin (panneau Réglages ou avertissement Alertes) |
| `getent passwd` | 1 ms | au premier contenu d'infobulle/de bureau (propriétaires des processus) |
| `systemd-stats.sh` | deux requêtes `systemctl list-units` (système et `--user`) | infobulle ou bulle de bureau CHARGE avec **Unités systemd** actif, à l'intervalle lent |

## Total

| Composant | Points d'un cœur | Part de la machine 12 cœurs |
| --- | --- | --- |
| Boucle du shell (1 s, mesuré) | +0,60 | 0,05 % |
| Scripts au repos | +0,23 | 0,019 % |
| **Surcoût total** | **≈ +0,83** | **≈ 0,07 %** |

Au refresh de 5 s, le surcoût total tombe à ≈ 0,4 point d'un cœur (≈ 0,03 % de
la machine). Le refresh par défaut est 2 s ; ces totaux correspondent au point
de mesure à 1 s, et relever l'intervalle réduit la part du shell.

## Pourquoi c'est économe

- **Un seul échantillonneur pour tout le shell.** `lib/SystemMetrics.qml` est
  un singleton : les configurations multi-écrans partagent les mêmes lectures
  `/proc` et les mêmes timers.
- **Échantillonnage selon la collecte.** Chaque échantillonneur s'enregistre
  par liste de références et ne tourne que tant que sa source est cochée dans
  Données. Décocher une source arrête complètement ses lectures et ses timers.
  Masquer un segment de barre ne l'arrête pas ; une pile de bureau que l'écran
  ne peut pas montrer — autre espace de travail, fenêtre par-dessus, écran
  éteint, verrouillage — dépose ses échantillonneurs de détail jusqu'à son
  retour. Les historiques de graphe, eux, continuent : ils suivent les sources
  de Données, pas la surface.
- **Détails à la demande.** Listes de processus, fréquence CPU et adresses LAN
  (WAN seulement avec la recherche optionnelle) sont récupérées à l'ouverture
  du tooltip, pas en tâche de fond, et l'échantillonnage de la fréquence
  s'arrête dès que le tooltip se ferme. Les valeurs PSI suivent le tick rapide,
  mais seulement tant qu'une surface les affiche : une bulle ouverte, ou une
  pile de bureau qui porte les tableaux de pression.
- **Pas de polling quand le système peut pousser.** État et santé de la
  batterie, SSID et état du lien viennent d'UPower et de NetworkManager via
  D-Bus.
- **Les graphes ne coûtent presque rien.** Un graphe d'infobulle, c'est un
  ajout dans un tableau par tick (≈10 µs) et une reconstruction des glyphes
  (≈0,05 ms), et seulement tant que l'infobulle est ouverte. Les graphes disque
  et batterie ont besoin d'une minute pleine : `/proc/diskstats` est donc relu
  au tick rapide tant que la source DISQUE est cochée dans Données (< 1 ms) et
  le flux batterie vient de propriétés UPower déjà en mémoire.
- **Les piles de bureau n'ajoutent aucun échantillonneur.** Elles réutilisent
  les données collectées : une reconstruction du contenu par tick
  rapide pour chaque pile visible, sur tous ses modules (≈0,05 ms chacun, sans
  processus), et une par minute quand une fenêtre la couvre. L'occlusion se
  calcule à partir de la géométrie des clients Hyprland, sans processus de
  polling.
- **Routes relues au changement, pas chaque seconde.** `/proc/net/route` et
  `/proc/net/ipv6_route` ne sont relus que lorsque NetworkManager signale un
  lien qui apparaît, disparaît ou change d'état, à l'ouverture du tooltip NET,
  et au tick lent comme filet de sécurité ; le tick rapide ne relit que
  `/proc/net/dev`.
- **Chemins `/proc` sans processus.** Tout ce qui peut être une simple lecture
  de fichier (`/proc/stat`, `meminfo`, `loadavg`, `net/dev`, `pressure/*`,
  `diskstats`, `uptime`, état zswap) passe par un `FileView`, sans lancer de
  processus.
- **Scripts éphémères, avec timeouts.** `findmnt`, `ps`, `alerts.sh` et
  `temperature.sh` sont encadrés par `timeout` : un montage réseau mort ou une
  requête systemd bloquée ne peut pas figer le widget.
- **Scripts allégés.** Le scan des températures regroupe la résolution des
  liens de périphériques en un seul appel `readlink` (30 ms → 14 ms), et
  `alerts.sh` détecte les zombies avec `ps` + `awk` au lieu d'une boucle bash
  sur `/proc` (82 ms → 21 ms).

## Coûts acceptés

- L'intervalle de refresh est le choix de conception : un moniteur système
  qui se met à jour au rythme du curseur Échantillonnage rapide (1–5 s,
  défaut 2 s). Le passer à 5 s réduit le surcoût du shell à peu près
  proportionnellement.
- Les listes Top CPU/Top RAM de LOAD réutilisent ces snapshots : elles ne
  tournent que tooltip LOAD ouvert, ou toutes les 5 s pour une bulle LOAD de
  bureau dont l'interrupteur est actif (≈19 ms par snapshot, comme ci-dessus).
- Un tooltip ouvert n'est pas gratuit : les tableaux CPU, RAM et E/S disque
  échantillonnent à la cadence de la barre tant qu'ils sont affichés. Mesuré
  sur le processus du shell entier (barre, horloge et tous les plugins — pas
  YASSM seul), tooltip CPU ouvert à 1 s : 2,95 % d'un cœur contre 1,10 % quand
  le pointeur est ailleurs, soit ≈1,85 point de plus pour le tooltip, ≈19 ms
  par seconde pour le snapshot de processus et sa table de propriétaires.
  Tout s'arrête quand le pointeur sort. La part de YASSM dans ce socle de
  1,10 % est de ≈0,6–0,9 point : retirer le widget de la barre ramène le shell
  à 0,03–0,18 %.
- Le RSS n'est pas reporté ici : le processus du shell est partagé avec tous
  les autres plugins et sa taille résidente fluctue de plus que l'empreinte
  propre de YASSM (quelques Mo d'objets QML et un modèle de tooltip de 20
  lignes), donc tout chiffre isolé serait du bruit.
