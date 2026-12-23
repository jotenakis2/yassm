# Les scripts de YASSM

[English](scripts.md) | **Français**

Ce document décrit le rôle, le contrat d'entrée/sortie et les garanties de
chaque script auxiliaire (shell et Python) du plugin. Il complète `performance.md` (coûts) et le
`README` (comportement visible).

Tous les scripts sont lancés **par l'interpréteur** (`bash script.sh`,
`timeout N bash script.sh`, ou `/usr/bin/python3 -I script.py` pour les
auxiliaires Python) depuis QML : le bit exécutable n'est pas requis pour
fonctionner, même s'il est conservé sur la majorité des fichiers.

---

## 1. Vue d'ensemble

```
Quickshell (QML)
├── SystemMetrics.qml ── collecte périodique et à la demande
│   ├── temperature.sh        capteurs et ventilateurs
│   ├── cpu-freq.sh           fréquences par cœur
│   ├── detect-gpu.sh         détection GPU (toutes les 60 s, JSON cartes)
│   ├── disk-devices.sh       disques entiers + drapeau factice/ignoré
│   ├── net-procs.py          trafic TCP par processus (NET étendu)
│   ├── gpu-procs.py          moteurs/mémoire GPU par processus (GPU étendu)
│   ├── wifi-freq.sh          SSID / fréquence / signal
│   ├── power-rails.sh        chemins des rails d'alimentation (Apple)
│   ├── brightness-paths.sh    chemins écran / rétroéclairage clavier
│   ├── alerts.sh             unités en échec + zombies
│   ├── systemd-stats.sh      comptes systemd services/minuteurs (système + user)
│   ├── wan-lookup.sh         adresse publique (opt-in)
│   ├── system-age.sh         installation / dernière mise à jour
│   ├── packages.sh           comptes de paquets (pacman, flatpak, mise)
│   ├── updates.sh            mises à jour en attente par écosystème
│   ├── deps.sh               outils manquants
│   ├── net-session.sh        lecture/écriture des totaux réseau
│   └── power-state.sh        lecture/écriture des horodatages batterie
├── BarWidget.qml ── interaction et état
│   ├── save-history.sh       écriture des graphes (15 s)
│   ├── load-history.sh       relecture au démarrage
│   ├── alerts-log.sh         ajout d'une alerte (verrou + rotation)
│   ├── proc-snapshot.sh      instantané processus (CPU/RAM/DISK/LOAD)
│   ├── disk-io.sh            E/S par processus (DISK)
│   ├── pid-action.py         inspecter PID/groupe, signaux via pidfd
│   ├── record-write.sh       ajout CSV.zst de l'enregistreur (opt-in)
│   ├── list-apps.sh          entrées .desktop pour le sélecteur
│   ├── launch-app.sh         lancement d'une application
│   ├── command-open.sh       commande personnalisée en terminal
│   ├── command-view.sh       exécution + « Appuyez sur Entrée »
│   ├── sensors-open.sh       ouvre le rapport capteurs
│   └── alerts-view.sh        rapport d'alertes dans un pager
├── SettingsPanel.qml ── transfert des réglages et dialogues thémés
│   ├── settings-export.sh    écrit le fichier de réglages choisi
│   ├── settings-import.sh    lit le fichier de réglages choisi
│   ├── open-settings.sh      lanceur IPC du panneau de réglages
│   └── install-open-settings.sh  installe les lanceurs CLI/bureau
├── sensors-view.sh           (lancé par sensors-open.sh)
└── check.sh                  qualité locale (hors exécution du plugin)
```

Tous les scripts sauf `check.sh` vivent dans `scripts/` ; `check.sh` reste à la
racine, à côté de `manifest.json` et `tests/`.

Répertoire d'état commun :

```text
${XDG_STATE_HOME:-$HOME/.local/state}/yassm/
├── history.json      graphes des cinq dernières minutes
├── net-session       totaux réseau de la session (avec id de boot)
├── power             horodatages batterie
├── alerts.log        journal court des alertes
├── gpu-procs-state.json  derniers compteurs de moteurs DRM (privé, 600)
├── recorder/         flux CSV.zst long terme opt-in (privé)
├── history.XXXXXX    temporaire de save-history.sh
├── .alerts.log.XXXXXX  temporaire de rotation
├── .power.XXXXXX     temporaire de power-state.sh
└── .net-session.XXXXXX  temporaire de net-session.sh
```

---

## 2. Tableau récapitulatif

| Script | Rôle | Appelant | Cadence | Sortie |
| --- | --- | --- | --- | --- |
| `temperature.sh` | capteurs °C et ventilateurs | `SystemMetrics` | rapide (cadence d'échantillonnage) | lignes tabulées |
| `cpu-freq.sh` | MHz par cœur | `SystemMetrics` | rapide (tooltip CPU) | `index MHz` |
| `detect-gpu.sh` | détection GPU (toutes cartes DRM) | `SystemMetrics` | toutes les 60 s tant que la source GPU est active | JSON sur une ligne `{primary,cards[]}` |
| `disk-devices.sh` | disques entiers + drapeau ignoré | `SystemMetrics` | une fois/démarrage | `nom<TAB>0|1` |
| `net-procs.py` | trafic TCP par processus | `SystemMetrics` | NET étendu ouvert, chauffe 250 ms + tick rapide | lignes JSON de sockets |
| `gpu-procs.py` | usage/mémoire GPU par processus | `SystemMetrics` | GPU étendu ouvert, 250 ms + tick rapide | JSON `{slots}` |
| `wifi-freq.sh` | SSID / fréquence / signal | `SystemMetrics` | rapide (tooltip NET) | `clé valeur` |
| `power-rails.sh` | chemins des rails Apple | `SystemMetrics` | au démarrage | `total/ac <TAB> chemin` |
| `brightness-paths.sh` | chemins des rétroéclairages | `SystemMetrics` | une fois | `screen/keyboard <TAB> brightness <TAB> max` |
| `alerts.sh` | unités en échec, zombies (âge fourni par l'appelant) | `SystemMetrics` | 60 s | lignes tabulées |
| `systemd-stats.sh` | comptes systemd services/minuteurs (système + user) | `SystemMetrics` | bulle LOAD avec **Unités systemd** actif, intervalle lent | lignes tabulées par scope |
| `wan-lookup.sh` | adresse publique | `SystemMetrics` | opt-in, cache 5 min | JSON ipinfo |
| `system-age.sh` | dates installation/maj | `SystemMetrics` | premier usage (contenu Uptime) | 4 lignes |
| `deps.sh` | dépendances absentes | `SystemMetrics` | premier besoin (Réglages/Alertes) | `type<TAB>outil<TAB>usage` |
| `net-session.sh` | totaux réseau persistés | `SystemMetrics` | collecte réseau activée + écriture 60 s | `rx tx` |
| `power-state.sh` | horodatages batterie | `SystemMetrics` | démarrage + changements | 4 lignes `clé valeur` |
| `save-history.sh` | écrit `history.json` | `BarWidget` | 15 s | — |
| `load-history.sh` | relit `history.json` | `BarWidget` | démarrage | JSON |
| `alerts-log.sh` | ajoute une alerte | `BarWidget` | à l'alerte (10 min/type) | — |
| `settings-export.sh` | écrit le fichier de réglages | `SettingsPanel` | à l'export | — |
| `settings-import.sh` | lit le fichier de réglages | `SettingsPanel` | à l'import | JSON |
| `proc-snapshot.sh` | table des processus | `BarWidget` | tooltip CPU ou LOAD | marqueur `--proc-snapshot-v4--` + TSV 8 champs |
| `disk-io.sh` | E/S par processus | `BarWidget` | tooltip DISK | `pid<TAB>comm<TAB>read_bytes<TAB>write_bytes<TAB>effective_uid<TAB>starttime` |
| `pid-action.py` | inspecte PID/groupe, signale via pidfds | `BarWidget` | ouverture/action boîte PID | JSON / code de sortie |
| `record-write.sh` | ajoute une trame CSV zstd | `BarWidget` | tick de l'enregistreur opt-in | — |
| `open-settings.sh` | ouvre le panneau de réglages via IPC | CLI/bureau/raccourci | clic | — |
| `install-open-settings.sh` | installe les lanceurs CLI/bureau | manuel | une fois | chemins installés |
| `list-apps.sh` | applications installées | `SettingsPanel` | ouverture du sélecteur | `id<TAB>nom` |
| `launch-app.sh` | lance une application | `BarWidget` | clic | — |
| `command-open.sh` | terminal de commande | `BarWidget` | clic | — |
| `command-view.sh` | exécute + attend Entrée | `command-open.sh` | clic | — |
| `sensors-open.sh` | ouvre le rapport capteurs | `BarWidget` | clic | — |
| `sensors-view.sh` | rapport `sensors` | `sensors-open.sh` | clic | rapport + Entrée |
| `alerts-view.sh` | rapport d'alertes | `BarWidget` | clic | rapport + pager |
| `check.sh` | tests et lint locaux | développeur / CI | à la demande | journal |

---

## 3. Collecte système (`lib/SystemMetrics.qml`)

### 3.1 `temperature.sh`

**Rôle** : lire les capteurs de température et les ventilateurs depuis
`/sys/class/hwmon` et `/sys/class/thermal`, sans dépendre de `lm_sensors`.

**Entrée** : aucune.

**Sortie** (stdout) :

```text
<millidegrés>\t<libellé>\t<chemin sysfs relatif à /sys/class>
fan\t<rpm>\t<libellé>\t<chemin sysfs>
```

Exemple :

```text
47800	Package id 0	hwmon/hwmon0/temp1_input
fan	2150	CPU Fan	hwmon/hwmon3/fan1_input
```

**Déroulé**

1. Parcourt tous les `temp*_input` lisibles.
2. Ignore une valeur non numérique, nulle (sentinelle « pas de lecture ») ou
   hors de `(-200000, 200000)` millidegrés.
3. Choisit le libellé : `*_label` s'il existe et n'est pas `temp`, sinon le
   `name` du périphérique hwmon, sinon `hwmon`.
4. Mémorise les noms de périphériques et les valeurs brutes pour dédupliquer.
5. Parcourt ensuite les `thermal_zone*/temp` et écarte une zone qui :
   - porte le même libellé qu'un périphérique hwmon déjà listé,
   - ou lit à ±0,2 °C d'une valeur hwmon (interfaces lues à quelques ms),
   - ou, sur Apple Silicon, est un miroir `cpu-pXX-thermal` des clusters
     macsmc `P?-cluster Tp...`.
6. Parcourt les `fan*_input` et imprime le RPM (un ventilateur à l'arrêt
   reste listé).

**Garanties** : ne bloque pas (lectures sysfs bornées), n'échoue pas sur un
capteur absent, déduplique les interfaces qui exposent le même capteur.

**Coût** : un parcours sysfs, proportionnel au nombre de capteurs.

### 3.2 `cpu-freq.sh`

**Rôle** : fréquence courante par cœur (tooltip CPU, ligne de puissance).

**Entrée** : aucune.

**Sortie** : une ligne par cœur, `index MHz` :

```text
0 2600
1 2600
```

**Déroulé** : glob `/sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq`
(kHz) ; ignore un fichier illisible ou non numérique ; divise par 1000 ;
extrait l'index du chemin.

**Garanties** : `nullglob`, donc aucun fichier → aucune sortie (machine sans
cpufreq) sans erreur.

### 3.3 `detect-gpu.sh`

**Rôle** : découvrir chaque carte GPU DRM (jusqu'à 4) et les sources pour lire
utilisation, mémoire, température, puissance et état runtime PM.

**Entrée** : aucune.

**Sortie** : un objet JSON sur une ligne ; les champs historiques de la carte
principale restent en tête et `cards` liste chaque carte :

```json
{"kind":"agx","path":"/sys/class/drm/card1/device/agx_stats","command":"","memory":"/sys/class/drm/card1/device/gpu_memory","primary":"gpu","cards":[{"id":"gpu","card":"card1","driver":"aurora","slot":"","name":"aurora","kind":"agx","path":"...","command":"","memory":"...","vramUsed":"","vramTotal":"","vramTotalBytes":"0","temperature":"","power":"","sysfs":"/sys/class/drm/card1/device"}]}
```

Chaque carte porte `id`, `card`, `driver`, `slot`, `name`, `kind`, `path`,
`command`, `memory`, `vramUsed`, `vramTotal`, `vramTotalBytes`, `temperature`,
`power` et `sysfs` ; `kind` vaut `sysfs`, `nvidia`, `agx` ou `none`.
`primary` est l'id de la carte avec la plus grande VRAM (ou la première
utilisable).

**Ordre de préférence par carte**

1. `gpu_busy_percent` en sysfs (lecture gratuite, ne réveille pas un GPU
   NVIDIA suspendu) ;
2. `nvidia-smi` si installé (le JSON porte la commande complète, lancée plus
   tard par QML) ;
3. `agx_stats` (Apple Silicon) ;
4. `none` : l'infobulle affiche `--`, mais `gpu_memory` reste disponible quand
   présent.

**Garanties** : le JSON est échappé (`\` et `"`), sur une ligne, et le graphe
de liens sysfs n'est jamais parcouru avec `find -L` (qui peut bloquer). Le
gating runtime PM des lectures en direct se fait dans QML (`gpuGate`). Le
script de découverte lit lui-même `power/runtime_status` : quand une carte est
`suspended` ou `suspending`, il rapporte toujours le chemin `vramTotal` mais
ne lit pas `mem_info_vram_total`, et rapporte `vramTotalBytes: "0"` au lieu
de réveiller la carte. Le script est relancé toutes les 60 s tant que la
source GPU est active pour repérer une carte qui apparaît ou disparaît ; une
topologie inchangée laisse les lectures en direct intactes.

### 3.4 `wifi-freq.sh`

**Rôle** : détails du lien Wi-Fi sans privilèges.

**Entrée** : nom d'interface (premier argument).

**Sortie** : lignes `clé valeur`, dans cet ordre possible :

```text
ssid Maison
freq 2447
signal -47
```

**Déroulé** : `iw dev <iface> link` ; extrait `freq`, `SSID`, `signal` ;
si `iw` ne donne rien (droits ou pilote), bascule sur `nmcli -t -f
IN-USE,FREQ device wifi list` pour la fréquence seule.

**Garanties** : interface absente → sortie 0 immédiate ; toute valeur est
validée avant impression (nombres, SSID borné à la ligne).

### 3.5 `power-rails.sh`

**Rôle** : localiser les rails « puissance système » et « entrée secteur » du
`macsmc` (Apple Silicon), pour que QML les lise ensuite en `FileView` sans
process.

**Sortie** :

```text
total\t/sys/class/hwmon/hwmon2/power1_input
ac\t/sys/class/hwmon/hwmon2/power3_input
```

**Déroulé** : parcourt `power*_input`, lit `*_label`, met en minuscules, et
compare des motifs larges (`system power`, `total power`, `ac power`,
`charger power`…). Rien n'est imprimé sur une machine sans ces rails, ce qui
est une réponse normale.

### 3.6 `alerts.sh`

**Rôle** : source unique des alertes (tooltip et rapport).

**Entrée** : `all` (défaut), `units` ou `zombie` ; un second argument est
l'âge minimum des zombies, que la barre transmet depuis son réglage
**Déclencher après**.

**Environnement** : `YASSM_ZOMBIE_MIN_AGE` (secondes, défaut 60) pour un
lancement manuel qui ne passe pas le second argument.

**Sortie** :

```text
system\t<unité>
user\t<unité>
zombie\t<pid>\t<nom>\t<âge_s>\t<ppid>\t<nom_du_parent>
```

**Déroulé**

1. `systemctl --failed --no-legend --plain --no-pager` (système puis
   `--user`), extraction de la première colonne.
2. `ps -eo pid=,ppid=,stat=,etimes=,comm=` vers un `awk` qui :
   - mémorise pid, ppid, état, âge et nom (les champs suivants sont
     recollés pour les noms contenant des espaces) ;
   - ne garde que les états `Z` plus vieux que le seuil ;
   - résout le nom du parent depuis la même table (`?` si inconnu).

**Garanties** : un `ps` unique (pas de `/proc` en bash), seuil configurable,
aucune écriture.

### 3.7 `wan-lookup.sh`

**Rôle** : recherche **opt-in** de l'adresse publique et du pays via
`ipinfo.io`.

**Entrée** : aucune.

**Sortie** : réponse JSON de `ipinfo.io/json`, **plafonnée à 4 Kio**.

**Déroulé** :

```bash
timeout 5 curl -fsS --max-time 5 --max-filesize 4096 https://ipinfo.io/json | head -c 4096
```

`--max-filesize` rejette une réponse annoncée trop grande ; `head -c` ferme le
pipe après 4 Kio même si le serveur ignore `Content-Length` (réponse chunked).
QML ne parse que si le texte commence par `{`, puis valide la forme de l'IP.

**Déclenchement** : uniquement si un widget a activé **Réglages → Données →
Adresse publique (ipinfo.io)** ; cache de 5 minutes ou changement de lien.

### 3.8 `system-age.sh`

**Rôle** : date d'installation et dernière mise à jour.

**Sortie** : quatre lignes :

```text
9 sept. 2026
1788904800
7 déc. 2026
1796598000
```

(date lisible, timestamp, date de mise à jour, timestamp).

**Déroulé**

La date d'installation est la **plus ancienne** de trois sources plausibles :
un journal tronqué ou rotationné ne peut donc plus la faire reculer vers la
dernière mise à jour.

1. Première ligne de `/var/log/pacman.log` (première transaction =
   installation, tant que le journal commence bien là) ;
2. date de naissance de `/` (`stat -c %W`, survit à une purge du journal) ;
3. `%INSTALLDATE%` du paquet `base`, quand `%W` vaut 0 (overlayfs, ext4
   ancien).

Un candidat vide, nul, antérieur à 2000 ou dans le futur est ignoré, et un
journal plus vieux que le système de fichiers de plus de 30 jours est traité
comme étranger et écarté. La date de mise à jour reste la dernière ligne
`[ALPM] starting full system upgrade` ou `[ALPM] upgraded` des 5000 dernières
lignes des **2 Mio** finaux du journal.

**Garanties** : lecture bornée (2 Mio / 64 Kio), aucune dépendance à un
format de locale pour QML (les timestamps accompagnent les dates). Les hooks
de test (`YASSM_PACMAN_LOG`, `YASSM_BASE_DESC`, `YASSM_FS_BIRTH`) ne sont lus
que s'ils sont définis.

**Cadence** : lancé au premier usage (première infobulle Uptime ou bulle de
bureau exposée), et relancé après une transaction pacman (`pacman.log`
modifié, debounce 4 s).

### 3.9 `deps.sh`

**Rôle** : lister les outils dont l'absence retire une fonctionnalité.

**Sortie** : `<type><TAB><outil><TAB><usage>`, avec `type` ∈
`required|optional`, uniquement pour les outils absents.

**Déroulé** : tableau interne de dépendances, `command -v` pour chacune.
`btop` et `nvidia-smi` ne sont pas listés : ce sont des conforts, pas des
défauts.

**Cadence** : lancé au premier besoin (panneau Réglages, avertissement
d'outil manquant ou bulle Alertes), pas au démarrage.

### 3.10 `net-session.sh`

**Rôle** : conserver les totaux réseau cumulés d'un démarrage (pas au-delà).
Les totaux suivent les compteurs d'interface que lit aussi le panneau réseau
d'Omarchy, donc les deux surfaces affichent le même nombre ; le fichier ne sert
qu'à traverser les redémarrages du shell et à empêcher le total de reculer
quand un lien se réinitialise.

**Entrée** :

```text
net-session.sh read
net-session.sh write <rx_kb> <tx_kb>
```

**Sortie de `read`** : `rx tx` si le fichier appartient au boot courant, sinon
rien.

**Fichier d'état** : `<boot_id> <rx> <tx>` (une ligne, mode 600).

**Déroulé de `write`**

1. Refuse un id de boot vide ou des totaux non numériques (1–18 chiffres).
2. Refuse un répertoire d'état lié, crée le répertoire, le passe en 700.
3. Écrit dans un `mktemp`, `chmod 600`, puis `mv -f` (rename atomique).

**Déroulé de `read`**

1. Refuse un fichier lié ou non régulier ; refuse plus de 1 Kio.
2. Lit avec `dd iflag=nofollow bs=1024 count=1`.
3. Vérifie l'id de boot, puis `rx`/`tx` sur 1–18 chiffres.
4. Imprime la ligne normalisée.

**Garanties** : O_NOFOLLOW, taille bornée, champs bornés, écriture atomique.

**Cadence** : lecture dès que la collecte réseau est activée (la source NET
est collectée), pour ne pas perdre le trafic avant la première infobulle
NET ; écriture toutes les 60 s tant qu'une infobulle NET ou une bulle NET de
bureau exposée consomme les totaux, et seulement si les totaux ont bougé.

### 3.11 `power-state.sh`

**Rôle** : horodatages « câble branché » et « charge en cours » pour garder
les durées justes après un redémarrage du shell.

**Entrée** :

```text
power-state.sh read
power-state.sh write <0|1> <plugged_ms> <charging_ms>
```

**Sortie de `read`** :

```text
boot <uuid>
plugged 0|1
plugged_since <epoch_ms>
charging_since <epoch_ms>
```

**Déroulé** : mêmes contrôles que `net-session.sh` (répertoire 700, fichier
régulier non lié, lecture bornée à 4 Kio avec `dd iflag=nofollow`, écriture
`mktemp` + `mv`). `write` valide `0|1` et deux entiers de 1–18 chiffres.

**Garanties** : un fichier de forme inattendue est ignoré, jamais interprété
comme une durée.

### 3.12 `proc-snapshot.sh`

**Rôle** : instantané compact des processus pour les tables CPU/RAM/DISK et les
tops LOAD (ticks, RSS lu séparément, propriétaire, par PID).

**Sortie** : le marqueur `--proc-snapshot-v4--` suivi d'un tableau compact
tabulé à 8 champs par ligne :

```text
--proc-snapshot-v4--
<pid>\t<uid>\t<ppid>\t<threads>\t<ticks>\t<starttime>\t<rssKb>\t<comm>
```

`ticks` vaut utime + stime, `starttime` est le champ 22 de
`/proc/<pid>/stat`, et `rssKb` est le champ 24 (pages résidentes) multiplié par
la taille de page puis divisé par 1024. Les tabulations, CR et LF de `comm`
sont aplatis en espaces ; un `comm` vide devient `pid <pid>`.

**Déroulé** : un `find` pour les propriétaires, une lecture de chaque
`/proc/[0-9]*/stat` (caractères de contrôle aplatis) et une passe `awk` qui
valide chaque ligne et émet le format v4 ; `YASSM_PROC_ROOT` remplace `/proc`
pour les tests. Le script applique des plafonds de `8192` processus, `1 Mio` au
total, lignes de `4096` octets et noms de `64` octets, et QML revérifie ceux-là
plus son plafond de `8194` lignes : PID en double, ligne malformée ou plafond
dépassé font échouer tout l'instantané pour que QML garde sa base précédente.

**Garanties** : une passe, travail borné, aucun instantané partiel n'atteint le
calcul des pourcentages CPU ; QML revérifie le marqueur, le nombre de lignes,
les champs et les bornes.

### 3.13 `disk-io.sh`

**Rôle** : compteurs d'E/S par processus, transformés en débits par QML.

**Sortie** : 6 colonnes tabulées :
`pid<TAB>comm<TAB>read_bytes<TAB>write_bytes<TAB>effective_uid<TAB>starttime`.
`starttime` est le champ 22 de `/proc/<pid>/stat` et vaut vide s'il est
illisible ; les tabulations, CR et LF de `comm` sont aplatis en espaces, et un
`comm` vide devient `pid <pid>`.

**Déroulé** : pour chaque `/proc/<pid>` lisible, lit `/proc/<pid>/io` (seules
les clés `read_bytes`/`write_bytes`), `/proc/<pid>/comm`, l'UID effectif de la
ligne `Uid:` de `/proc/<pid>/status` et le temps de démarrage de
`/proc/<pid>/stat`. Les processus dont `io`, `comm` ou `status` est illisible
(autres utilisateurs) ou sans UID sont ignorés.

### 3.14 `packages.sh`

**Rôle** : compter les paquets que porte la machine.

**Sortie** : `<clé><TAB><nombre>`, une ligne par lecture, `-1` quand l'outil
n'est pas installé :

```text
pacman_explicit 277
pacman_total    1056
pacman_foreign  8
flatpak_user    0
flatpak_system  7
mise_user       55
mise_system     0
```

**Déroulé** : `pacman -Qe`, `pacman -Q` et `pacman -Qm` pour les comptes
explicite, complet et hors dépôt (`-Qm` liste ce qu'aucun dépôt ne fournit :
constructions AUR et paquets installés depuis un fichier) ; `flatpak list
--user|--system` sans filtre, donc runtimes compris — ce sont des paquets que
la machine porte, et le total de la barre parle de ce qui est installé, pas de
ce que l'utilisateur a choisi ; `mise ls --global` pour les outils, ce qui
ignore le projet du répertoire courant et compte chaque outil une fois, en
`système` quand une de ses entrées vient d'un fichier sous `/etc/mise`.

**Garanties** : un binaire absent imprime `-1` et non zéro, pour que
l'infobulle affiche un tiret au lieu d'un compte qui se lirait « aucun ». Le
processus tourne sur le tick lent (10 s par défaut, 30 s au plus) et seulement
tant que la source Paquets est cochée ; les trois outils coûtent environ
150 ms ensemble, surtout `mise`.

### 3.15 `updates.sh`

**Rôle** : compter les mises à jour en attente des trois écosystèmes.

**Sortie** : `<clé><TAB><nombre>`, une ligne par écosystème, `-1` quand la
vérification n'a pas pu aboutir :

```text
pacman  0
flatpak 0
mise    1
```

**Déroulé** : `checkupdates --nocolor` synchronise dans une base jetable, donc
le vrai `/var/lib/pacman/sync` n'est pas touché — un simple `pacman -Qu` ne
saurait que ce que la dernière vraie synchro a apporté, parfois vieux de
plusieurs jours. Le code de sortie 2 signifie « rien à mettre à jour » ; tout
autre échec répond `-1`. Sans pacman-contrib, le script retombe sur
`pacman -Qu` plutôt que de perdre la lecture. `flatpak remote-ls --updates`
répond depuis le résumé en cache, installations utilisateur et système
additionnées, applications seulement.
`mise outdated --json` interroge les registres : l'appel est donc plafonné à
30 s et par le budget mural restant, et un échec répond `-1` plutôt qu'un faux
zéro ; les noms d'outils sont au premier niveau du JSON, comptés à leur
indentation de deux espaces.

Le script entier a un **budget mural de 45 s** (il tourne sous un `timeout 60`
externe côté QML) : `checkupdates` (ou son repli `pacman -Qu`) a jusqu'à 20 s,
chaque scope flatpak jusqu'à 10 s, `mise outdated` jusqu'à 30 s, et chaque
plafond est ramené au temps restant. Une étape qui épuise le budget imprime
`-1` au lieu de perdre sa ligne, donc les trois écosystèmes répondent quand
même. `YASSM_UPDATES_BUDGET` remplace le budget pour les tests (1–45 s ; les
autres valeurs sont ignorées).

**Garanties** : une synchro miroir (le téléchargement de la base n'a lieu que
si le miroir en a publié une nouvelle) et un appel de registre borné pour
mise, environ une seconde avec un cache chaud, le tout dans le budget de
45 s sur un miroir lent ou un cache froid. Le processus tourne sur son propre
timer **horaire**, seulement tant que la source Paquets est cochée : une
vérification de mises à jour n'a rien à faire sur un tick de 10 s, ni sur une
boucle de 15 minutes qui martèlerait les miroirs.

### 3.16 `brightness-paths.sh`

**Rôle** : localiser les fichiers sysfs de l'écran et du rétroéclairage
clavier, pour que QML les lise via des `FileView` sans processus.

**Sortie** :

```text
screen	/sys/class/backlight/apple-panel-bl/brightness	/sys/class/backlight/apple-panel-bl/max_brightness
keyboard	/sys/class/leds/kbd_backlight/brightness	/sys/class/leds/kbd_backlight/max_brightness
```

**Déroulé** : prend le premier rétroéclairage lisible et la première LED dont
le nom contient `kbd` et `backlight`, vérifie que le maximum est un entier
positif, et imprime les trois chemins. Un périphérique absent n'imprime rien,
ce qui est une réponse normale.

---

### 3.17 `disk-devices.sh`

**Rôle** : lister les disques entiers pour la table d'E/S par disque et
marquer les périphériques factices/ignorés (`nom<TAB>0` réel, `nom<TAB>1`
ignoré).

**Déroulé** : lire `/proc/diskstats`, garder les noms de disques entiers
(`nvmeXnY`, `sdX`, `vdX`, `mmcblkX`, `xvdX`, `dasdX`), vérifier `hidden=1` en
sysfs et le fichier udev `/run/udev/data/b<major>:<minor>` pour
`UDISKS_IGNORE=1` ou `SYSTEMD_READY=0`. Les crochets de test `YASSM_SYSFS_ROOT`,
`YASSM_UDEV_ROOT` et `YASSM_DISKSTATS` permettent aux fixtures de tourner sans
toucher l'hôte.

### 3.18 `net-procs.py`

**Rôle** : ajouter à NET le débit TCP par processus sans root.

**Sortie** : un tableau JSON de lignes de sockets `{inode, pid, uid, name,
start, sent, recv, established}` (plafonné à 16 384 sockets, 16 384 processus
et 4096 descripteurs par processus). `start` est le temps de démarrage du
processus propriétaire (champ 22 de `/proc/<pid>/stat`, en ticks d'horloge
depuis le boot) ; avec `pid`, il désigne un seul run de processus pour une
action PID, et vaut `""` sans propriétaire lisible. Utilise les compteurs
d'octets `ss -tineH` et les
lignes de continuation `bytes_sent`/`bytes_received` ; relie les inodes de
sockets via `/proc/<pid>/fd` ; les sockets illisibles retombent sur le libellé
du cgroup et l'uid est déduit de `user-<uid>.slice` / `user@<uid>.service`
quand `ss` l'omet. QML transforme les relevés successifs en débits et affiche
la table `proc` ; UDP/QUIC n'est pas attribué. Crochets de test
`YASSM_PROC_ROOT` et faux `ss` dans `PATH`.

### 3.19 `gpu-procs.py`

**Rôle** : usage des moteurs et mémoire GPU par processus pour GPU étendu.

**Sortie** : un objet JSON `{"slots":{"<slot-pci>":[{"name","pid","uid",
"pids","count","util","memKb","starttimes"}]},"held":{"<slot-pci>":
"asleep"|"cooldown"}}`, plafonné à `processLimit` (1–30, 10 par défaut,
passé en deuxième argument ; `DEFAULT_LIMIT` / `MAX_LIMIT` dans le script).
`starttimes` associe chaque PID de la ligne à son temps de démarrage (champ
22 de `/proc/<pid>/stat`, en ticks d'horloge depuis le boot). Lit les
compteurs de clients DRM et la mémoire `drm-resident-*` dans
`/proc/<pid>/fdinfo/<fd>` et différencie les cycles par rapport au relevé
précédent stocké dans `~/.local/state/yassm/gpu-procs-state.json` (0600,
remplacement atomique) ; `nvidia-smi pmon` couvre NVIDIA. Le collecteur suit
le même gate runtime PM que les lectures GPU : le widget transmet la
décision du gate dans un objet JSON indexé par le chemin sysfs de la carte
(troisième argument), le collecteur échoue fermé sans lui, et `nvidia-smi
pmon` ne tourne qu'à l'intérieur de la fenêtre partagée de lecture, pour les
cartes autorisées par le gate. Une carte listée dans `held` comme `asleep`
n'est pas interrogée et n'a aucune ligne de processus ; une carte en
`cooldown` n'est pas interrogée non plus et le widget garde ses lignes
précédentes. Crochets de test `YASSM_SYSFS_ROOT`,
`YASSM_PROC_ROOT`, `XDG_STATE_HOME` et faux `nvidia-smi`.

### 3.20 `systemd-stats.sh`

**Rôle** : compter les services et minuteurs systemd actifs et en cours pour
les gestionnaires système et utilisateur, pour la ligne **Unités systemd** de
CHARGE.

**Sortie** : une ligne tabulée par scope :
`scope<TAB>services_actifs<TAB>services_en_cours<TAB>minuteurs_actifs<TAB>minuteurs_en_cours` ;
`scope` vaut `system` ou `user`.

**Déroulé** : lance `systemctl list-units --type=service,timer --all --plain
--no-legend --no-pager` pour le scope système et avec `--user` pour le scope
utilisateur, et compte les unités `.service` et `.timer` actives/en cours avec
`awk`. Un code de sortie non nul de `systemctl` imprime `-1` pour les quatre
compteurs de ce scope. Un `systemctl` absent, ou le `timeout 5` externe qui
tue le script avant qu'un scope ait imprimé, donne **aucune ligne** pour ce
scope ; QML traite un scope manquant comme `-1`, et un compteur négatif ou
illisible comme inconnu, donc les lignes LOAD affichent `--` plutôt que `0`.
Encadré par `timeout 5` côté QML.

## 4. État persistant

### 4.1 `save-history.sh`

**Rôle** : écrire le snapshot des graphes toutes les 15 s.

**Entrée** : JSON sur **stdin** (l'ancienne forme en argument reste acceptée).
Le snapshot ne contient que les séries qu'une surface de graphe peut utiliser :
source collectée, module présent sur la barre avec `showGraphs` ou dans une
widget de bureau avec `desktopShowGraphs`, et donnée existante (swap, capteurs,
batterie, GPU). Si aucune série ne qualifie, `BarWidget` n'écrit rien.

**Limite** : 1 Mio. Au-delà, le script refuse et ne lit qu'un octet de plus
que la limite (pas de chargement intégral).

**Déroulé**

1. Refuse un payload vide ou trop grand.
2. `umask 077` ; refuse un répertoire d'état lié ; crée l'état et le passe en
   700.
3. Écrit dans un `mktemp` du répertoire, `chmod 600`, puis `mv -f` sur
   `history.json`.

**Garanties** : un lecteur ne voit jamais un fichier à moitié écrit ; un lien
existant à la destination est remplacé, pas suivi ; le contenu est privé.

### 4.2 `load-history.sh`

**Rôle** : relire le snapshot au démarrage du shell.

**Entrée** : chemin de `history.json`.

**Sortie** : le JSON sur stdout, ou rien.

**Déroulé**

1. Refuse un chemin vide, un lien (`-L`) ou un non-fichier régulier.
2. Refuse une taille supérieure à 256 Kio (`stat`).
3. Lit avec `timeout 5 dd iflag=nofollow bs=65536 count=4` : O_NOFOLLOW ferme
   la course entre le contrôle et la lecture, et le nombre d'octets borne le
   flux.

**Côté QML** : `restoreHistories` ignore un JSON invalide, un fichier d'un
autre boot, ou un fichier plus vieux que la fenêtre d'historique ; sinon il
décale les séries du temps d'arrêt et garde la plus récente à droite.

### 4.3 `alerts-log.sh`

**Rôle** : ajouter une alerte au journal court (200 lignes max).

**Entrée** : `<clé> <libellé>`.

**Déroulé**

1. Nettoie et borne : clé en minuscules (≤ 32), libellé sans tabulation ni
   retour ligne (≤ 512).
2. Refuse un répertoire d'état lié, le crée en 700.
3. Verrou exclusif `flock` sur le **répertoire** d'état lui-même (`exec
   9<"${state_dir}"; flock -x -w 5 9`, attente max 5 s ; ignoré si `flock`
   n'est pas installé) : deux barres ne peuvent pas perdre une ligne pendant
   la rotation. Il n'y a pas de fichier de verrou.
4. Ajoute la ligne `<epoch><TAB><clé><TAB><libellé>` avec
   `dd oflag=append,nofollow notrunc`.
5. Rotation : lit les **256 derniers Kio** avec `dd iflag=nofollow`, garde les
   200 dernières lignes, écrit dans `mktemp`, `chmod 600`, `mv -f`.

**Limites** : `flock` est consultatif (seuls les écrivains coopératifs sont
sérialisés) ; il porte sur le descripteur du répertoire d'état déjà validé
(700), donc aucun chemin de verrou supplémentaire à opposer à un lien.

### 4.4 `settings-export.sh`

**Rôle** : écrire le JSON des réglages dans le fichier choisi.

**Entrée** : `<chemin>`, payload sur stdin.

**Déroulé** : refuse un chemin vide ou terminé par `/`, un lien, un répertoire
ou un fichier spécial existant ; exige le répertoire parent ; plafonne le
payload à 256 Kio ; écrit via un fichier exclusivement créé dans le répertoire
cible, `chmod 600`, puis `mv -f` (rename atomique).

**Garanties** : chemin choisi par l'utilisateur, payload borné, lien non suivi,
fichier privé, remplacement atomique.

### 4.5 `settings-import.sh`

**Rôle** : lire le fichier de réglages choisi.

**Entrée** : `<chemin>`.

**Sortie** : le JSON sur stdout.

**Déroulé** : refuse un chemin vide, lié ou non régulier ; refuse un fichier de
plus de 256 Kio ; lit avec `timeout 5 dd iflag=nofollow bs=65536 count=4`.

**Garanties** : `O_NOFOLLOW`, fichier régulier, taille bornée. QML vérifie
l'enveloppe et chaque valeur (types, bornes numériques, choix, formes des
cartes/listes, clés de prototype), n'applique qu'après confirmation, indique
dans le dialogue ce qu'un garde-fou a changé, et n'exécute jamais les commandes
importées.

**Garanties** : O_NOFOLLOW, fichier régulier, taille bornée. QML valide le
schéma, n'applique qu'après confirmation et n'exécute jamais les commandes
importées.

---

### 4.6 `record-write.sh`

**Rôle** : enregistreur long terme opt-in. Appelé par `BarWidget` comme
`record-write.sh <samples|processes> <session> <header> <max_bytes>
<retention_days>` ; stdin porte les lignes CSV (≤ 1 Mio). Nécessite `zstd`,
lancé en mono-thread au niveau 1 (`-q -1 -T1 --no-check -c`), ajoute une trame
compressée indépendante à un fichier privé sous
`~/.local/state/yassm/recorder/` avec `O_APPEND|O_NOFOLLOW` + fsync. Le flux
actif tourne à la moitié du budget de taille, afin qu'une longue session soit
elle aussi découpée en segments supprimables ; les fichiers sont retirés par
âge puis du plus ancien au plus récent avant chaque ajout, pour que le total du
dossier reste sous `max_bytes`. Refuse les chemins d'état liés et les arguments
invalides.

## 5. Rapports et actions

### 5.1 `alerts-view.sh`

**Rôle** : rapport complet ouvert au clic sur Alertes.

**Sortie** : un fichier temporaire passé au pager (`bat` si présent, sinon
`less -R +G`, sinon `cat`).

**Contenu**

1. Journal de la dernière heure (`journalctl -b -p 3 --since=-1h`).
2. Unités systemd en échec (système), avec 20 lignes de journal par unité.
3. Idem pour le gestionnaire utilisateur.
4. Zombies via `alerts.sh zombie`, reformatés.
5. Dix dernières alertes du journal, avec epoch validé (1–12 chiffres) et
   message tronqué.

**Garanties** : le journal est lu par `dd iflag=nofollow` sur ses 256 derniers
Kio avant `tail` ; une ligne mal formée est ignorée, pas interprétée.

### 5.2 `sensors-view.sh`

**Rôle** : rapport `sensors` dans un terminal flottant.

**Déroulé** : prend le focus (`hyprctl`), lance `grc --colour=on sensors` quand
`grc` est présent (repli sur `sensors` brut si grc échoue), attend Entrée. Si
`sensors` manque, affiche la consigne d'installation.

### 5.3 `sensors-open.sh`

**Rôle** : lancer `sensors-view.sh` dans un terminal identifié
`org.omarchy.yassm-sensors`, puis lui donner le clavier (deux tentatives à 1 s
d'intervalle, la fenêtre pouvant apparaître en retard).

### 5.4 `launch-app.sh`

**Rôle** : lancer une entrée `.desktop` du sélecteur de clic.

**Entrée** : identifiant d'application (nom de fichier sans `.desktop`).

**Validation** : `^[A-Za-z0-9_+][A-Za-z0-9._+-]*$` — jamais un chemin.

**Déroulé**

1. Cherche `<id>.desktop` dans `XDG_DATA_HOME/applications`, puis dans chaque
   `XDG_DATA_DIRS/applications`.
2. Lit `Exec=` (≤ 4096 caractères) et `Terminal=` (≤ 16).
3. Retire les codes de champ (`%f`, `%U`…) de la commande.
4. Entrée terminal → `omarchy-launch-tui` avec les mots déjà séparés (pas de
   shell) ; sinon `uwsm-app -- gtk-launch <id>.desktop`.

### 5.5 `list-apps.sh`

**Rôle** : alimenter le sélecteur d'applications des Réglages.

**Sortie** : `id<TAB>nom`, triée par nom.

**Déroulé** : parcourt les répertoires `applications` dans l'ordre
utilisateur puis système, ignore les doublons d'id, les entrées `NoDisplay=true`
ou `Hidden=true`, et les noms vides. Le nom est tronqué à 256 caractères.

### 5.6 `command-open.sh`

**Rôle** : lancer la commande personnalisée d'un clic dans un terminal.

**Entrée** : `[--no-wait] <commande…>`.

**Déroulé**

- Avec attente : `omarchy-launch-or-focus-tui --app-id=org.omarchy.yassm-command
  bash command-view.sh "$@"` ; `command-view.sh` exécute puis attend Entrée.
- Sans attente : `omarchy-launch-tui --app-id=… bash -lc "$*"` (le launcher
  reconstruit sa ligne sans guillemets, donc on passe directement au terminal).
- Prend le focus deux fois (la fenêtre se mappe en retard).

**Note** : c'est le seul endroit où une chaîne saisie par l'utilisateur est
exécutée par un shell. Le texte vient des Réglages, pas d'une source externe.

### 5.7 `command-view.sh`

**Rôle** : exécuter la commande et garder la sortie lisible.

**Déroulé** : `bash -lc "$*"` (échec toléré), puis invite
« Appuyez sur Entrée » / « Press Enter » selon `LANG`, puis `read`.

---

### 5.8 `pid-action.py`

**Rôle** : inspecter un processus ou un groupe PID en mode App et le signaler
sûrement.

**Commandes** : `inspect <pid>` renvoie JSON `{uid,name,command,starttime}` ;
`inspect-group <pid>...` renvoie `{uid,members:[...],gone:[...]}` ;
`signal <pid> <starttime> <TERM|KILL>` ouvre un pidfd, vérifie le temps de
démarrage et l'appartenance à l'utilisateur courant puis appelle
`pidfd_send_signal` ; `signal-group <TERM|KILL> <pid> <starttime>...` vérifie
chaque membre avant d'en signaler un seul. Un temps de démarrage manquant
(vide) ne désigne aucun run de processus et est refusé comme argument
invalide ; zéro est valide (le PID 1 démarre au tick 0). `inspect` et
`inspect-group` renvoient le temps de démarrage courant. Codes : 0 succès,
2 processus disparu ou PID réutilisé, 3 arguments invalides, 1 autre échec.
Aucun chemin d'élévation.

### 5.9 `open-settings.sh`

**Rôle** : ouvrir le panneau de réglages YASSM via l'IPC du shell
(`omarchy-shell io.github.jotenakis2.yassm open`). Installé sous
`~/.local/bin/yassm-settings`.

### 5.10 `install-open-settings.sh`

**Rôle** : installer le lanceur CLI (`~/.local/bin/yassm-settings`), l'entrée
bureau `yassm-settings.desktop` et l'icône YASSM. Ne modifie jamais la
configuration Hyprland ; imprime l'exemple de raccourci à la place.

## 6. Qualité : `check.sh`

`check.sh` est le garde-fou local (et CI). Il exécute, dans l'ordre :

1. `omarchy plugin validate .` ;
2. `bash -n` sur tous les scripts ;
3. **vrai** ShellCheck (`--enable=all`, `-x`, `-P SCRIPTDIR`), avec refus
   explicite d'un ShellCheck en mode compatibilité ;
4. les tests Node : graphes, restauration d'historique, stats, mode de
   processus, durcissement, détection/multi-cartes GPU, montages, disques,
   RAPL, enregistreur, fixtures réseaux/GPU par processus, largeurs de blocs,
   capteurs, géométrie desktop, panneau de réglages, tables i18n, actions PID
   et garde-fous de régression ;
5. la cohérence des versions (`manifest.json`, `README.md`, `README-fr.md`) et
   de l'id avec le nom du répertoire ;
6. les contrats de scripts : JSON de `detect-gpu.sh`, format de
   `temperature.sh`, absence de miroirs de capteurs, écriture/relecture de
   `history.json` ;
7. `qmllint` sur `lib/` (zéro avertissement) et sur les widgets (seuls les
   avertissements Quickshell attendus sont tolérés) ;
8. le refus de `Color.` non qualifié (shadowing Qt 6.12).

---

## 7. Invariants communs

| Invariant | Mise en œuvre |
| --- | --- |
| Un process court, jamais de démon | chaque script se termine ; QML les lance via `timeout` |
| Entrées bornées | `dd iflag=nofollow` + `bs`/`count`, `head -c`, `tail -c`, `stat` |
| Écritures atomiques | `mktemp` dans le répertoire cible, `chmod 600`, `mv -f` |
| Répertoire d'état privé | `umask 077`, refus d'un répertoire lié, `chmod 700` |
| Pas de shell implicite | argv directs ; seul `command-*-.sh` exécute un texte utilisateur |
| Sorties stables | formats tabulés ou JSON sur une ligne, champs validés côté QML |
| Aucun réseau sauf opt-in | `wan-lookup.sh` (ipinfo.io) et le ping `ping.omacom.io`, tous deux désactivés par défaut |

---

## 8. Lancer un script à la main

```bash
cd ~/.config/omarchy/plugins/io.github.jotenakis2.yassm

bash scripts/temperature.sh
bash scripts/alerts.sh all
bash scripts/system-age.sh
bash scripts/deps.sh
bash scripts/systemd-stats.sh
bash scripts/wifi-freq.sh wlan0
bash scripts/net-session.sh read
bash scripts/power-state.sh read
bash scripts/load-history.sh "${XDG_STATE_HOME:-$HOME/.local/state}/yassm/history.json"

# Écritures (répertoire d'état temporaire pour ne pas toucher au vrai) :
XDG_STATE_HOME=$(mktemp -d) bash scripts/save-history.sh <<< '{"savedAt":1,"series":{}}'
XDG_STATE_HOME=$(mktemp -d) bash scripts/alerts-log.sh service "test"
```

Le bit exécutable n'étant pas uniforme, préfixer par `bash` évite toute
surprise.

---

## 9. Ajouter un script : liste de contrôle

1. En-tête `#!/usr/bin/env bash`, `# shellcheck enable=all`,
   `set -euo pipefail`.
2. Entrée validée (regex, longueur, type de fichier) avant tout usage.
3. Lecture bornée : `dd iflag=nofollow` ou `head -c` / `tail -c`.
4. Écriture atomique : `mktemp` dans le répertoire cible, `chmod 600`, `mv -f`.
5. Sortie documentée (tabulations ou JSON une ligne), jamais de texte libre
   multi-lignes vers QML.
6. `timeout` côté QML, durée la plus courte possible.
7. Ajout à `bash -n` et à ShellCheck dans `check.sh`, plus un garde-fou dans
   `tests/regressions.test.mjs`.
8. `chmod 755` pour rester cohérent avec le reste du dépôt.
