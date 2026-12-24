# YASSM — MDD des données étendues

[English](mdd-donnees-etendues.md) | **Français**

**Objet :** inventaire de référence de toutes les informations ajoutées ou
modifiées par **Données étendues** (`showExtended`), pour les **12 sources de
`dataModules`**.

**Vérifié sur :** `2.5`, 17 décembre 2026.
**Fichiers de référence :** `TooltipContent.qml`, `lib/SystemMetrics.qml`,
`BarWidget.qml`, `SettingsPanel.qml`, `DesktopWindow.qml`, `lib/Format.qml`,
`lib/I18n.qml`, `scripts/*.sh`.

> Ce document décrit ce que le code affiche réellement aujourd'hui, y compris
> lorsque le résumé du README est plus ancien que le code (§ 5).

---

## 1. Portée, vocabulaire et conventions

### 1.1 Ce qu'est « Données étendues »

Un ensemble de lignes, sections, colonnes et colonnes supplémentaires de
tableaux affichés dans le contenu d'un module (infobulle de barre ou bulle de
widget de bureau) lorsque le drapeau étendu du module est actif. Le contenu est
construit par `TooltipContent.content(segment, withProcesses)` :

- **barre** : `withProcesses = true` — les tableaux de processus sont inclus ;
- **bureau** : `withProcesses = true` (`DesktopWindow.qml`) — les tableaux de
  processus sont inclus sur les deux surfaces (les autres lignes étendues
  restent).

Les graphes, les seuils, les couleurs, les ticks et l'échantillonnage de base
d'une source ne sont pas des données étendues : ils ont leurs propres réglages.

### 1.2 Résolution du drapeau étendu

Chaque surface a un drapeau global historique et une carte de choix par module :

| Surface | Drapeau global historique | Défaut | Carte par module |
| --- | --- | --- | --- |
| Infobulles de barre | `extendedTooltips` (`root.showExtended`) | `true` | `extendedModules` |
| Widgets de bureau | `desktopExtended` | `false` | `desktopExtendedModules` |

Résolution dans `BarWidget.qml` :

```text
extendedFor(module) =
    carte[module] présente ? carte[module] === true : showExtended
desktopExtendedFor(module) =
    carte[module] présente ? carte[module] === true : desktopExtended
```

Puis `TooltipContent.content()` remplace `showExtended` par ce choix effectif
pour le module rendu ; les clés de segment `netDown`, `netUp` et `netOffline`
sont ramenées au module `net`, et `diskRead` / `diskWrite` à `disk` (sans
Unique dans DISQUE, les segments E/S de la barre se séparent comme NET ; chaque
infobulle séparée s'intitule `DISK R` ou `DISK W`, ne garde que le débit live,
le graphe, la colonne disque étendue et la colonne processus de sa direction,
et ignore le graphe miroir).

**Règle absolue :** une source doit être cochée dans `dataModules` pour être
échantillonnée et affichée. Les choix étendus ne contournent jamais ce
maître-interrupteur.

**Modules proposés dans le sous-menu Réglages → Données étendues :**
`cpu`, `load`, `memory`, `swap`, `gpu`, `disk`, `net`, `power`, `packages`
(ordre de `extendedModuleKeys`). `uptime`, `temp` et `alerts` n'y figurent pas
et n'ont aucun champ étendu (§ 3.1, § 3.10 et § 3.12).

### 1.3 Portée de l'échantillonnage étendu

Le drapeau étendu pilote surtout le **rendu**. Quelques échantillons coûteux
ne sont armés que par un module étendu et survolé/exposé :

- `wants(module, hovered)` = `collects(module) && ((extendedFor(module) && hovered) || (desktopExtendedFor(module) && desktop(module)))`.
  Il arme : fréquences CPU, pression PSI (si n'importe lequel de `load`,
  `cpu`, `memory`, `disk` est étendu et actif) et détails Swap (`swapDetailEnabled`).
- `setDiskIoUser` est armé par `wants("disk", hovered)` : infobulle DISK
  étendue survolée dans la barre ou bulle DISK de bureau exposée (E/S par
  processus).
- D'autres valeurs existent dès que la source est collectée, ou dès qu'une
  option dédiée est active, même si leur **affichage** est réservé à l'étendu.

| Propriété / échantillon | Provenance | Cadence / armement |
| --- | --- | --- |
| `coreFreqMhz[]` | `scripts/cpu-freq.sh` → `/sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq` (kHz ÷ 1000 → MHz) | tick rapide (`fastIntervalMs`, 2 s par défaut) tant que `cpuFreqEnabled` (`wants("cpu", survol)`) |
| `cpuPressure10/60/300`, `memoryPressure*`, `memoryPressureFull*`, `ioPressure*`, `ioPressureFull*` | `/proc/pressure/cpu`, `/proc/pressure/memory`, `/proc/pressure/io` (`some` / `full`, `avg10`, `avg60`, `avg300`) | tick rapide tant que `pressureEnabled` (`wants` de `load`, `cpu`, `memory` ou `disk`) |
| `diskReadKib`, `diskWriteKib` (+ historiques) | `/proc/diskstats`, disques entiers seulement (nvmeXnY, sdX, vdX, mmcblkX, xvdX, dasdX), secteurs 512 octets ÷ temps écoulé → KiB/s | tick rapide tant que `diskEnabled` (la source `disk` collectée) |
| `diskProcesses[]` | `scripts/disk-io.sh` → `/proc/<pid>/io` (`read_bytes`, `write_bytes`), `/proc/<pid>/comm` et l’UID effectif de `/proc/<pid>/status` ; différences ÷ temps écoulé, une ligne par PID, triées par débit total, plafonnées à `maxProcesses` / `desktopMaxProcesses` (10 par défaut) | Processus lancé au survol de l’infobulle DISK de barre ou à l’exposition d’une bulle DISK de bureau quand l’étendu du disque est actif ; rafraîchi toutes les `refreshInterval` secondes (réglage Échantillonnage rapide, 1–5 s, défaut 2 s), plus un second relevé de base après 250 ms |
| `swapDevices[]` | `/proc/swaps` : nom, type, taille KiB, utilisé KiB ; `zram = nom.startsWith("/dev/zram")` | tick lent (`slowIntervalMs`, 10 s par défaut) tant que `swapDetailEnabled` |
| `zramStats{nom}` | `/sys/block/<zram>/mm_stat` : `orig_data_size`, `compr_data_size`, `mem_used_total` (octets ÷ 1024 → KiB ; le rendu utilise `memKb` comme compressé) | tick lent tant que `swapDetailEnabled` |
| `zswapOriginalKb`, `zswapCompressedKb`, `zswapEnabled` | `/proc/meminfo` (`Zswapped:`, `Zswap:`) et `/sys/module/zswap/parameters/enabled` | `/proc/meminfo` au tick rapide ; paramètre zswap relu au tick lent / à l'armement |
| `memoryBuffersKb`, `memorySharedKb`, `kernelTotalKb` | `/proc/meminfo` : `Buffers`, `Shmem`, et `max(0, Slab − SReclaimable) + KernelStack + PageTables + VmallocUsed + Percpu` | tick rapide tant que `memoryEnabled` |
| `kernelPercent` | `/proc/stat` : `(system + irq + softirq)` delta ÷ total delta × 100 | tick rapide tant que `cpuEnabled` |
| `gpuPowerMw` | `/sys/class/drm/card*/device/agx_stats`, champ `power_mw` (mW) | `gpuSampleInterval` (rapide pour `agx`), tant que `gpuEnabled` et `gpuKind === "agx"` |
| `gpuTemperatureC` (AGX) | `/sys/class/drm/card*/device/agx_stats`, champs `temperature_raw` et `temperature_scale` : `raw / (scale × 64)`, retenu dans `[0, 150]` °C ; `temp*_input` hwmon reste la voie `/ 1000` des autres cartes | `gpuSampleInterval` (rapide pour `agx`), tant que `gpuEnabled` et `gpuKind === "agx"` |
| `powerAverageW`, `powerAverageAt` | moyenne exponentielle du flux du pack (sortie ou entrée selon charge), constante de temps 15 min, recalculée sur `batteryPowerNowW` (sysfs `power_now`) ou `batteryPowerW` (UPower `changeRate`) | tick rapide tant que `batteryEnabled && hasBattery` ; remise à zéro aux changements charge/secteur |
| `batteryTemperatureC` | `/sys/class/power_supply/<nativePath>/temp` (dixièmes de °C ÷ 10) ; repli sur un capteur `temperatures` dont le nom contient `batt` | FileView + relecture toutes les 60 s tant que le chemin existe et `batteryEnabled` |
| `batteryCycles` | `/sys/class/power_supply/<nativePath>/cycle_count` | FileView + relecture horaire (1 h) tant que le chemin existe |
| `batteryEnergyCapacityWh`, `batteryHealth`, `batteryEnergyWh` | UPower : `energyCapacity` (`EnergyFull`), `healthPercentage`, `energy` | propriétés réactives du périphérique batterie |
| `screenBrightness*`, `keyboardBrightness*` | `scripts/brightness-paths.sh` découvre une fois les chemins et maxima (`/sys/class/backlight/*`, `/sys/class/leds/*kbd*backlight*`) ; FileViews les relisent | découverte au démarrage ; relecture toutes les 5 s tant que `hasBrightness` |
| `updatesPacmanNames[]`, `updatesFlatpakNames[]`, `updatesMiseNames[]` | `scripts/updates.sh` (mêmes listings que les compteurs) | timer horaire tant que `packagesEnabled`, rafraîchi à l'ouverture de la bulle PAQUETS (délai anti-rafale 60 s), et forcé après une transaction pacman / `pacman.log` stabilisé (debounce 4 s) |
| `installDate`, `installEpoch`, `updateDate` | `scripts/system-age.sh` : première transaction `pacman.log` / naissance de `/` / `INSTALLDATE` de `base` pour l'installation ; dernière ligne `[ALPM] starting full system upgrade` ou `[ALPM] upgraded …` pour la mise à jour | au premier usage (première infobulle Uptime ou bulle de bureau exposée) et relancé après une transaction pacman (`pacman.log` modifié, debounce 4 s) |
| `gatewayV4`, `networkInterface` | `/proc/net/route` (route par défaut IPv4, drapeau UP, plus petite métrique, hors `lo`, hex little-endian) et `/proc/net/ipv6_route` (repli IPv6) | relecture sur changement de lien NetworkManager, au tick lent si `networkEnabled`, et à l'ouverture de l'infobulle NET |
| `wifiLevel` | `/proc/net/wireless` (niveau de l'interface active), repli sur `signal` de `iw` dans `wifi-freq.sh` | tick rapide tant que `wifiDetailEnabled && activeWifi` (armé dès que NET est survolé/exposé, indépendamment de l'étendu) |

---

## 2. Vue d'ensemble des 12 sources

| # | Source (`dataModules`) | Libellé UI | Choix étendu par module | Apport de Données étendues |
| --- | --- | --- | --- | --- |
| 1 | `uptime` | Démarrage / Uptime | **non** | Aucun champ étendu : l'infobulle affiche toujours `Time since install` / `Install date` / `Last update` à l'identique sur les deux surfaces ; le temps depuis le démarrage reste la valeur/titre du module |
| 2 | `packages` | Paquets | oui | Noms des paquets en attente de mise à jour sous chaque écosystème (20 max au total, + compteur du reste) |
| 3 | `cpu` | CPU | oui | Fréquences par cœur (mode Texte), PSI CPU `some`, ligne noyau dans `proc` |
| 4 | `load` | Charge / Load | oui | Deux tableaux PSI : `some` (CPU, RAM, disque) et `full` (RAM, disque) |
| 5 | `gpu` | GPU | oui | Puissance GPU (AGX uniquement) et température, une seule section `data` avec toutes les lignes GPU visible sur bureau en étendu |
| 6 | `memory` | Mémoire / RAM | oui | Tampon, Partagée, colonne `htop` (barre), PSI RAM `some`/`full`, ligne noyau `proc` |
| 7 | `swap` | Swap | oui | Table des périphériques, sections zram et zswap avec lignes de compression et ratio |
| 8 | `disk` | Disque / Disk | oui | Débits E/S, table PSI E/S `some`/`full`, E/S par processus (barre) |
| 9 | `net` | Réseau / Network | oui | Passerelle IP, nom de l'interface, puissance Wi-Fi (dBm) ; drapeau WAN sur bureau étendu ; disposition bureau une ligne par entrée |
| 10 | `temp` | Capteurs / Sensors | **non** | Aucun champ étendu |
| 11 | `power` | Puissance / Power | oui | Batterie : débit lissé, autonomie estimée, température, énergie max, cycles, santé. Machine : luminosité écran et clavier |
| 12 | `alerts` | Alertes / Alerts | **non** | Aucun champ étendu |

---

## 3. Détail par source

### 3.1 `uptime` — Démarrage / Uptime

**Choix étendu :** **non** (absent de `extendedModuleKeys` ; aucun
`ctx.showExtended` dans `uptimeTooltip`). L'infobulle est identique sur la
barre et sur le bureau, sans vue compacte spécifique.

Le mode normal affiche toujours trois lignes, dans cet ordre :

| Élément affiché | Propriété(s) `SystemMetrics` | Format / unité | Provenance / calcul | Conditions et surface |
| --- | --- | --- | --- | --- |
| `Time since install` / `Installé depuis` | `installEpoch` | `N jour(s)` / `N day(s)` (singulier/pluriel i18n) ou `inconnu` / `unknown` si l'époque est absente/invalide | `ageDays = max(0, floor((Date.now()/1000 − installEpoch) / 86400))` | Toujours affiché, barre et bureau. |
| `Install date` / `Date d'installation` | `installDate` | Date courte localisée ou `inconnu` / `unknown` | `scripts/system-age.sh`, longueur ≤ 24 | Toujours affiché, barre et bureau. |
| `Last update` / `Mise à jour` | `updateDate` | Date courte localisée ou `inconnu` / `unknown` | Dernière ligne `[ALPM] starting full system upgrade` ou `[ALPM] upgraded …` de `pacman.log` (via `system-age.sh`), longueur ≤ 24 | Toujours affiché, barre et bureau. |

- Le temps depuis le démarrage (`uptimeSeconds`) n'est **pas** une ligne de
  l'infobulle : il est déjà affiché comme valeur du module (segment de barre
  `formatUptime(metrics.uptimeSeconds)` et valeur du titre du widget de bureau
  via `moduleValue("uptime")`).
- `installDate`, `installEpoch` et `updateDate` proviennent de
  `scripts/system-age.sh`, lancé au premier usage (première infobulle Uptime
  ou bulle de bureau exposée) puis relancé après une transaction pacman ;
  `installDate` est aussi utilisé par le bloc PAQUETS (`Dernière mise à jour
  pacman`).
- Les valeurs sont alignées à droite, sans deux-points, sur les deux surfaces.

### 3.2 `packages` — Paquets / Packages

**Choix étendu :** oui. **Défaut :** barre `true`, bureau `false`.

| Élément affiché | Propriété(s) `SystemMetrics` | Format / unité | Provenance / calcul | Conditions et surface |
| --- | --- | --- | --- | --- |
| Noms des mises à jour en attente, sous chaque ligne d'écosystème (`pacman`, `flatpak`, `mise`) | `updatesPacmanNames[]`, `updatesFlatpakNames[]`, `updatesMiseNames[]` | Texte, une ligne indentée de deux espaces par paquet ; nom tronqué à 30 caractères (`29 + …`) | `scripts/updates.sh` : premier champ de `checkupdates --nocolor` (ou `pacman -Qu` en repli), `flatpak remote-ls --updates --columns=application` (user + system), clés de premier niveau de `mise outdated --json`. Chaque liste est plafonnée à 200 noms côté script et au parsing ; caractères de contrôle retirés, `trim`, longueur ≤ 120 avant troncature d'affichage | Affiché si `showExtended`, sous la ligne de compteur de l'écosystème correspondant. Barre et bureau. |
| `… +N` | `updatesPacman`, `updatesFlatpak`, `updatesMise` et listes ci-dessus | Petit texte atténué `… +N` | `nameLimit = 20` noms affichés au total, dans l'ordre pacman → flatpak → mise. `N = max(0, pendingCount − shownCount)` où `pendingCount` = somme des compteurs en attente (bornés à ≥ 0) et `shownCount` = noms effectivement affichés | Affiché si `showExtended` et `N > 0`, après la dernière ligne de noms. Barre et bureau. |

**Précisions :**

- Les compteurs de paquets (`pacmanExplicit`, `pacmanTotal`,
  `pacmanForeign`, `flatpakUser`, `flatpakSystem`, `miseUser`,
  `miseSystem`, `omarchyPluginsEnabled`, `omarchyPluginsTotal`), les compteurs
  de mises à jour (`updatesPacman/Flatpak/Mise`) et la date de dernière mise à
  jour (`updateDate`) sont **déjà dans la vue par défaut**, pas des données
  étendues.
- Un écosystème sans nom (échec de la vérification, compteur `-1`) n'affiche
  pas de ligne de noms ; son compteur de mise à jour affiche `--`.
- Les noms sont affichés en rôle de thème `package`, un par ligne, sans
  largeur de tableau commune ; le nombre total de noms affichés ne dépend pas
  de la surface.
- Une transaction pacman terminée (surveillance de `/var/log/pacman.log`,
  debounce 4 s) force une nouvelle vérification des mises à jour, des compteurs
  de paquets et de `system-age.sh` (donc `updateDate`) ; le timer horaire reste
  le repli pour flatpak, mise et les dépôts distants qui changent sans
  transaction locale.

### 3.3 `cpu` — CPU

**Choix étendu :** oui. **Défaut :** barre `true`, bureau `false`.

| Élément affiché | Propriété(s) `SystemMetrics` | Format / unité | Provenance / calcul | Conditions et surface |
| --- | --- | --- | --- | --- |
| Fréquence par cœur, à côté de l'usage du cœur | `coreFreqMhz[]` | `NNN MHz`, valeur arrondie, alignée à droite dans une colonne de largeur fixe, en texte secondaire ; `-- MHz` si MHz ≤ 0/non fini (cœur hors ligne) | `scripts/cpu-freq.sh` : `scaling_cur_freq` (kHz) ÷ 1000 → MHz, tableau dense indexé par cœur (0 pour les cœurs hors ligne) | **Mode d'affichage Texte** (`coreDisplay !== "pulse"`) uniquement, si `showExtended`. En mode Pulse, les fréquences ne sont pas dessinées. Barre et bureau. L'affichage `01 → 4% 2600 MHz` remplace la cellule sans MHz. |
| Disposition des cœurs en mode Texte | — | Colonnes : `max(2, ceil(nbCœurs / 10))` si étendu, contre `min(4, nbCœurs)` sans étendu ; écart entre colonnes 3 espaces avec étendu, 2 sans ; séparateur `│ ` avec étendu, `│` sans | Choix de mise en page dans `cpuTooltip` | Barre et bureau, mode Texte. Permet de loger la colonne MHz. |
| Section `pression` — `some` CPU | `cpuPressure10`, `cpuPressure60`, `cpuPressure300` | Trois colonnes `10s`, `60s`, `300s` ; chaque valeur `x.x%` (une décimale) ; étalées gauche/centre/droite sur la largeur du bloc | `/proc/pressure/cpu`, ligne `some avg10=… avg60=… avg300=…` | Affiché si `showExtended`. Le CPU n'a **pas** de ligne `full` (le noyau n'en expose pas). Barre et bureau. |
| Ligne `noyau` / `kernel` du tableau `proc` | `kernelPercent` | `0.0%` (une décimale), PID `0`, ligne en gras, dans le tableau `PID / Processus / CPU / Utilisateur` | `/proc/stat` : `kernel = values[2] + values[5] + values[6]` (system + irq + softirq) ; `kernelPercent = 100 × deltaKernel / deltaTotal`, borné 0–100 | Affiché si `showExtended` **et** `withProcesses`, sur la barre et le bureau. Le tableau `proc` (et son en-tête) est créé dès que `showKernel` ou des processus sont présents. |

**Échantillonnage :** `coreFreqMhz` est armé par `setCpuFreqUser` via
`wants("cpu", survol)` ; PSI par `setPressureUser` via `wants("cpu", …)` (ou
load/memory/disk) ; `kernelPercent` est calculé au même tick que `cpuPercent`
dès que `cpuEnabled`.

**Non étendu :** graphe CPU, usage par cœur (`corePercents`), répartition
vous/root/autres et table des processus utilisateur (hors ligne noyau) sont
déjà présents par défaut (la table des processus dépend d'un survol en barre
ou d'une bulle de bureau exposée).

### 3.4 `load` — Charge / Load

**Choix étendu :** oui (`extendedModuleKeys` ; les tests et le code le traitent
comme étendu malgré un ancien commentaire de `SettingsPanel.qml`).
**Défaut :** barre `true`, bureau `false`.

| Élément affiché | Propriété(s) `SystemMetrics` | Format / unité | Provenance / calcul | Conditions et surface |
| --- | --- | --- | --- | --- |
| Section `pression · some` (`pressure · some`) | `cpuPressure10/60/300`, `memoryPressure10/60/300`, `ioPressure10/60/300` | Tableau sur la grille de colonnes `10s / 60s / 300s` (mêmes colonnes que le tableau de charge) ; lignes CPU, RAM, Disque ; chaque valeur `x.x%` (une décimale) | `/proc/pressure/cpu`, `/proc/pressure/memory`, `/proc/pressure/io` : lignes `some`, champs `avg10`, `avg60`, `avg300` | Affiché si `showExtended`. Barre et bureau. |
| Section `pression · full` (`pressure · full`) | `memoryPressureFull10/60/300`, `ioPressureFull10/60/300` | Même grille `10s / 60s / 300s` ; lignes RAM et Disque uniquement ; chaque valeur `x.x%` | Mêmes fichiers PSI, lignes `full`. CPU n'a pas de ligne `full` | Affiché si `showExtended`. Barre et bureau. |

**Échantillonnage :** `setPressureUser` est armé via
`wants("load", survol)` (ou cpu/memory/disk) ; lecture des trois pseudo-fichiers
au tick rapide. Les deux tableaux sont vides de lignes CPU `full` par
construction, pas par filtre d'affichage.

**Non étendu — « Autres mesures » :** les lectures de `loadTooltip` dans la
section `Autres mesures` / `Other metrics` viennent de réglages indépendants
(`loadOtherCpu`, `loadOtherGpu`, `loadOtherRam`, `loadOtherSwap`,
`loadOtherDisk`, `loadOtherNet`, `loadOtherTasks`, `loadOtherSystemd`,
`loadTopCpu`, `loadTopRam`, et leurs équivalents `desktopLoad*`). Elles ne font
pas partie de Données étendues et sont désactivées par défaut. Les quatre
pourcentages (CPU, GPU, RAM, Swap) portent entre parenthèses le pic de la
fenêtre d'historique gardée et son âge (`(max 45% 3min ago)` en anglais,
`(max 45% il y a 3min)` en français), calculé depuis l'indice dans l'anneau et
l'intervalle de la série, avec les colonnes valeur, pic et âge complétées
d'espaces pour que les parenthèses s'alignent sur les lignes ; moins de
deux échantillons finis ou un GPU/swap indisponible laissent la ligne sans
suffixe. Tasks et Threads portent le même suffixe depuis leur historique
horodaté des compteurs (`134 (max 150 3min ago)`), enregistré tant que les
instantanés de processus tournent et élagué à la fenêtre de graphe configurée
par BarWidget. Si `psim` est trouvé dans le PATH, les libellés et valeurs CPU,
RAM (MEM), Tasks et Threads sont des liens cliquables qui lancent dans le
terminal de commande : CPU `psim --0 -c --header --footer` (`psim:cpu`), RAM
`psim --0 -m --header --footer` (`psim:mem`), Tasks
`psim --0 -p --header --footer` (`psim:open`) et Threads
`psim --0 -p --header --footer -T` (`psim:threads`). Dans le tableau étendu de
l'infobulle CPU, le libellé et la valeur `kernel` sont des liens
(`psim:kernel`) qui lancent `psim --0 -c -K --footer --header`. Les clics
passent par `scripts/psim-open.sh` et `scripts/psim-view.sh` : cinq modes fixes,
tableaux d'arguments fixes, aucune chaîne shell ni `bash -lc`, exécutable résolu
par `type -P` (alias/fonctions ignorés), fichier régulier absolu appartenant à
l'utilisateur ou root et non modifiable par le groupe/les autres, lancé sous
`env -i` avec un `PATH` fixe. `psim` reste optionnel et n'est jamais installé
par YASSM.
Les lignes systemd services/timers portent un petit libellé `user` au-dessus de
chaque compteur utilisateur entre
parenthèses ; dans une infobulle figée et épinglée de barre, chaque compteur
système est un lien `systemd:system:<unit>:<state>` et chaque compteur
utilisateur `systemd:user:<unit>:<state>`, qui ouvre dans le terminal de
commande
`systemctl [--user] list-units --type=<unit> --state=<state> --all --plain
--no-pager` (`openSystemdUnits`).
`loadOtherSystemd` lance `scripts/systemd-stats.sh` à l'intervalle lent tant
qu'une infobulle LOAD ou une bulle de bureau exposée affiche les compteurs ;
un scope illisible (requête en échec, `systemctl` absent, ou scope tué par le
timeout de 5 s avant d'avoir imprimé) s'affiche `--` plutôt que `0`.

### 3.5 `gpu` — GPU

**Choix étendu :** oui. **Défaut :** barre `true`, bureau `false`.

| Élément affiché | Propriété(s) `SystemMetrics` | Format / unité | Provenance / calcul | Conditions et surface |
| --- | --- | --- | --- | --- |
| Ligne `Puissance` / `Power` dans la section `data` | `gpuPowerMw` | `x.x W` (une décimale), `gpuPowerMw / 1000` | `agx_stats` : champ `power_mw` (milliwatts) lu par `applyAgxStats` sur `/sys/class/drm/card*/device/agx_stats` | Ajoutée seulement si `showExtended` **et** `gpuKind === "agx"` **et** `gpuPowerMw > 0`. Pas de ligne puissance pour les GPU `sysfs`/`nvidia` sans cette mesure. Barre et bureau. |
| Ligne `Température` / `Temperature` | `gpuTemperatureC` pour la carte primaire, `card.tempC` en multi-GPU | `x °C` arrondi | AGX : champs `agx_stats` `temperature_raw` / (`temperature_scale` × 64), retenus seulement dans `[0, 150]` °C, lus par `applyGpuAgx` ; les autres cartes gardent la voie hwmon `temp*_input / 1000` | Ajoutée seulement si `showExtended` **et** lecture > 0. L'AGX n'a pas de voie température hwmon ; barre et bureau. |
| Titre de section | — | `data` / `données` | `Yassm.I18n.t("head.data")` | Une seule section regroupe les mesures GPU hors utilisation (puissance, température, VRAM, VRAM UMA, VRAM UMA max) dans un tableau à deux colonnes : les lignes consécutives sont appariées avec `spreadCells()` et une dernière ligne orpheline reste seule ; plus de titres consommation ou mémoire séparés. |
| Ligne utilisation | `gpu` | `x.x %` ou `--` | L'utilisation est déjà portée par le graphe braille et la valeur de barre/titre | Le tooltip mono-GPU omet la ligne utilisation de la section `data` quand le graphe est dessiné ; quand le graphe est désactivé ou compte moins de deux échantillons, une ligne utilisation y figure en repli pour que l'infobulle ne soit jamais vide. |
| Section `proc` — usage et mémoire GPU par processus | `gpuProcessRows` (`{slot: [{name,pid,uid,pids,count,util,memKb,starttimes}]}`, plafonné à `processLimit` : 1–30, 10 par défaut) | Titre `Proc` ; colonnes `Processus / GPU / mémoire` (clés i18n `row.process`, `title.gpu`, `gpu.memory`), plus `Utilis.` seulement quand au moins une ligne a un propriétaire ; pas de colonne PID et aucune action au clic. Nom du processus tronqué à 15 cellules, pourcentage à une décimale, mémoire `formatKib(memKb)` | `scripts/gpu-procs.py` : `/proc/<pid>/fdinfo/<fd>` DRM (`drm-engine-*`, `drm-total-cycles-*`, `drm-resident-*`, `drm-client-id`, `drm-pdev`), deltas de cycles contre `~/.local/state/yassm/gpu-procs-state.json`, plus `nvidia-smi pmon` pour NVIDIA associé par slot PCI ; le collecteur suit le gate runtime PM du GPU, donc une carte endormie n'a aucune ligne, une carte en refroidissement garde ses lignes précédentes, et `nvidia-smi pmon` ne tourne que pour les cartes autorisées par le gate, à l'intérieur de la fenêtre partagée de lecture | Affichée si `showExtended` et lignes présentes, après les lignes de chaque carte ; une table par carte. Collecteurs lancés seulement quand GPU étendu est survolé/exposé (chauffe 250 ms puis tick rapide). Barre et bureau. |

**Non étendu :**

- Le graphe GPU (`gpuHistory`) porte la valeur d'utilisation (`gpu`) ; les
  lignes de mémoire unifiée (`VRAM UMA` = `gpuUmaUsedKb`, `VRAM UMA max` =
  `gpuUmaMaxKb`, lues via `gpu_memory` : `user_resident + kernel_resident`
  en octets ÷ 1024 → KiB et `limit` en octets ÷ 1024 → KiB, format
  `formatKib`) sont présentes **sans** l'étendu dans la seule section `data`.
  Aucune des deux lignes n'est conditionnée par Données étendues.
- L'échantillonnage de `gpuPowerMw` suit `gpuEnabled`/`gpuKind` (l'AGX est lu
  au tick rapide) ; le drapeau étendu ne fait que masquer/afficher la ligne.

### 3.6 `memory` — Mémoire / RAM

**Choix étendu :** oui. **Défaut :** barre `true`, bureau `false`.

| Élément affiché | Propriété(s) `SystemMetrics` | Format / unité | Provenance / calcul | Conditions et surface |
| --- | --- | --- | --- | --- |
| Ligne `Tampon` / `Buffer` | `memoryBuffersKb` | `formatKibAsGib` : GiB entiers, une décimale sous 10 GiB (`roundSize`), suffixe ` GiB` | `/proc/meminfo` : `Buffers:` (kB) | Affichée si `showExtended`. Barre : ligne supplémentaire après Cache, en texte normal. Bureau : s'ajoute à la grille deux colonnes après Cache (6 lignes : Total, Utilisée, Disponible, Cache, Tampon, Partagée). |
| Ligne `Partagée` / `Shared` | `memorySharedKb` | Même format `formatKibAsGib` | `/proc/meminfo` : `Shmem:` (kB) | Affichée si `showExtended`, même placement que Tampon. |
| Colonne `htop` sur la ligne `Utilisée` | `memoryTotalKb`, `memoryFreeKb`, `memoryCacheKb`, `memoryBuffersKb`, `memorySharedKb` | Deuxième valeur en GiB à droite de la ligne `Utilisée`, avec petite légende `htop` centrée au-dessus de la colonne | `htopUsedKb = max(0, total − free − cache − buffers + shared)` ; `memoryCacheKb = Cached + SReclaimable` ; `formatKibAsGib` | **Barre uniquement** : condition `showExtended && desktop !== true`. Le bureau étendu garde sa grille deux colonnes **sans** colonne htop. |
| Section `pression` — RAM | `memoryPressure10/60/300`, `memoryPressureFull10/60/300` | Tableau large : colonnes `10s / 60s / 300s`, lignes `some` / `full`, valeurs `x.x%` (une décimale), chaque ligne étalée sur la largeur du bloc | `/proc/pressure/memory` lignes `some` et `full`, champs `avg10`, `avg60`, `avg300` | Affichée si `showExtended`. Barre et bureau. |
| Ligne `noyau` / `kernel` du tableau `proc` | `kernelTotalKb` | `formatKib` (unité adaptative KiB/MiB/GiB/TiB selon la taille, arrondi `roundSize`), PID `0`, ligne en gras, dans le tableau `PID / Processus / RAM / Utilisateur` | `/proc/meminfo` : `max(0, Slab − SReclaimable) + KernelStack + PageTables + VmallocUsed + Percpu` (kB) ; `SReclaimable` est déjà dans Cache donc exclu | Affichée si `showExtended && kernelTotalKb > 0 && withProcesses`, sur la barre et le bureau. |

**Note `SWAP en RAM` (`swapInRam` / `desktopSwapInRam`) :** ce réglage
indépendant ajoute sous le widget RAM les lignes Swap (`usage`, périphériques,
zram, zswap) sans graphe ni titres de sections dédiées. Ces lignes suivent le
**choix étendu du module Swap** (`extendedModules.swap`, à défaut
`showExtended` de la surface), pas celui de la RAM. Chaque ligne de pool
conserve son nom en préfixe ; voir § 3.7 pour le détail des champs.

**Non étendu :** Total, Utilisée (`MemTotal − MemAvailable`), Disponible,
Cache (`Cached + SReclaimable`), le graphe mémoire, les processus utilisateur
et la répartition vous/root/autres sont déjà présents par défaut.

### 3.7 `swap` — Swap

**Choix étendu :** oui. **Défaut :** barre `true`, bureau `false`.

| Élément affiché | Propriété(s) `SystemMetrics` | Format / unité | Provenance / calcul | Conditions et surface |
| --- | --- | --- | --- | --- |
| Section `périphériques` / `devices` : une ligne par périphérique de swap | `swapDevices[]` (`name`, `sizeKb`, `usedKb`, `zram`, `type`) | Nom du périphérique à gauche ; groupe `utilisé / total (NN%)` aligné à droite sur une largeur de tableau commune ; tailles en `formatKibAsGib` mais un zéro affiché `0` (pas `0 GiB`) ; pourcentage entier `Math.round(100 × used / size)` | `/proc/swaps` via `applySwapDevices` : lignes de périphériques avec `sizeKb > 0` ; nom décodé (`\040`, `\011`, `\134`, `\012`) | Affichée si `extended` **et** `devices.length > 0`. Si aucun périphérique n'est listé, le bloc retombe sur la ligne de synthèse `utilisé / total (pourcent%)` seule (sans les badges de pools de la vue par défaut). Barre et bureau : même rendu deux colonnes sans deux-points. |
| Section `zram` : une ligne de compression par périphérique zram non vide | `swapDevices[]`, `zramStats[nom]` (`originalKb`, `memKb` ; `compressedKb` sert au seuil) | `original → <icône zip> compressé (ratio)` ; original et compressé en `formatKib` (champ de 9 caractères), ratio `original / compressé` avec `toFixed(2)` + `:1` ; si un seul zram dans sa section, le nom n'est pas répété ; sinon préfixe `nom  ` | `/sys/block/<zram>/mm_stat` : `orig_data_size` ÷ 1024 → `originalKb`, `mem_used_total` ÷ 1024 → `memKb` (utilisé comme compressé), `compr_data_size` ÷ 1024 → `compressedKb` (seuil). Seuil : `snapSwapKb(compressedKb) > 0`, soit ≥ 1024 KiB (1 MiB) | Affichée si `extended` et au moins un zram avec stats non vide. Si au moins un périphérique zram a des stats chargées (`zramDevices > 0`) mais qu'aucun n'atteint le seuil (compressé < 1 MiB), la section `zram` affiche `Vide` / `Empty` (petit texte atténué) en mode avec titres ; un périphérique sans stats chargées n'ouvre pas la section. En mode replié dans RAM (`withHeadings=false`), une ligne vide de zram n'est pas ajoutée et chaque ligne garde son nom de périphérique en préfixe. |
| Section `zswap` : ligne de compression ou `Vide` | `hasZswap` (`zswapEnabled` ou `compressed > 0` ou `original > 0`), `zswapOriginalKb`, `zswapCompressedKb` | `original → <icône zip> compressé (ratio)` ; même format que zram ; préfixe `zswap  ` en mode replié ; sinon mot `Vide` / `Empty` si le pool est actif mais vide | `/proc/meminfo` : `Zswapped:` → original (kB), `Zswap:` → compressé (kB) ; `/sys/module/zswap/parameters/enabled` (`Y`) → pool actif même vide | Affichée si `extended` et `hasZswap`. Avec titres (bubble Swap) : titre `zswap`, puis ligne de compression si `snapSwapKb(compressed) > 0`, sinon `Vide`. Sans titres (RAM) : ligne seulement si non vide. Barre et bureau. |

**Vue par défaut (non étendue) :** une ligne unique
`utilisé / total (pourcent%)` (pourcentages entiers, tailles formatées comme
ci-dessus) et, en deuxième colonne, des badges en petit texte nommant les pools
actifs : `zram` si un périphérique zram est présent, `zswap` si `hasZswap`.
Aucun détail de périphérique, aucune compression.

**Échantillonnage :** `swapDevices` et `zramStats` suivent
`swapDetailEnabled` (tick lent, armé par `wants("swap", survol)` ou
`desktopExtendedFor("swap")` exposé). `zswapEnabled` est relu avec les détails,
`zswapOriginalKb`/`zswapCompressedKb` sont extraits de `/proc/meminfo` déjà lu
pour la RAM/Swap.

### 3.8 `disk` — Disque / Disk

**Choix étendu :** oui. **Défaut :** barre `true`, bureau `false`.

| Élément affiché | Propriété(s) `SystemMetrics` | Format / unité | Provenance / calcul | Conditions et surface |
| --- | --- | --- | --- | --- |
| Section `disks` — tableau d'E/S par disque | `diskDeviceRows` (`name,read,write,busy`), `diskReadKib`, `diskWriteKib` | Titre `disk` ; colonnes `disk / R / W / Busy` (alignées à droite pour que `Busy` finisse sur le bord droit de la bulle) ; une ligne par disque entier (débits `R`/`W`, `busy` entier %, ligne `Total` masquée s'il n'y a qu'un disque) | `/proc/diskstats` par disque entier + `scripts/disk-devices.sh` marque les périphériques factices (udev `UDISKS_IGNORE=1`/`SYSTEMD_READY=0`, sysfs `hidden=1`) qui sont omis | Affichée si `showExtended`, avant la table de pression et les montages. Barre et bureau. |
| Section `e/s` / `io` — débits agrégés (conservés quand la table se replie) | `diskReadKib`, `diskWriteKib` | `R` + `formatRateField(diskReadKib)` et `W` atténué + `formatRateField(diskWriteKib)` ; champ fixe de 12 caractères, unités `KiB/s`, `MiB/s`, `GiB/s` (une décimale au-delà de 1 MiB/s) | `/proc/diskstats` : secteurs lus (`field 5`) et écrits (`field 9`), disques entiers filtrés par expression régulière, delta × 512 / 1024 / secondes écoulées → KiB/s | Alimente la table par disque et le graphe DISK ; les champs de débit à largeur réservée restent disponibles pour la ligne agrégée. Barre et bureau. |
| Section `pression` — table PSI E/S | `ioPressure10/60/300`, `ioPressureFull10/60/300` | Tableau large : colonnes `10s / 60s / 300s`, lignes `some` / `full`, valeurs `x.x%` (une décimale) | `/proc/pressure/io` : lignes `some` et `full`, `avg10`, `avg60`, `avg300` | Affichée si `showExtended`, après les montages. Barre et bureau. |
| Section `processus (user)` / `proc (user)` — E/S par processus | `diskProcesses[]` (`pid`, `name`, `read`, `write`, `uid`) | Le tableau reprend la grille PID / Processus / valeur / Utilisateur des tables CPU et RAM : une ligne par PID, nom tronqué à 15 cellules (`14 + …`), valeur `R` + `formatRateField(read / 1024)` + `W` + `formatRateField(write / 1024)` dans un champ fixe de 28 cellules, puis l’utilisateur ; si la liste est vide : `Aucune E/S` / `No I/O` en petit texte atténué avec largeur réservée | `scripts/disk-io.sh` lit `/proc/[0-9]*/io` (`read_bytes`, `write_bytes`), `/proc/[0-9]*/comm` et l’UID effectif de `/proc/[0-9]*/status` pour les processus lisibles de l’utilisateur courant ; `BarWidget.applyDiskIo` calcule les deltas entre deux relevés divisés par le temps (`elapsed >= 0.5 s`), conserve une ligne par PID avec son UID effectif, trie par `read + write` décroissant, garde les `maxProcesses` / `desktopMaxProcesses` premiers (10 par défaut). Le premier relevé est une base, un second relevé est déclenché après 250 ms | Affichée si `showExtended` **et** `withProcesses`, sur la barre et le bureau. Le processus est lancé au survol de l’infobulle DISK de barre ou à l’exposition d’une bulle DISK de bureau quand l’étendu disque est actif, puis rafraîchi toutes les `refreshInterval` secondes (réglage Échantillonnage rapide, 1–5 s, défaut 2 s). |

**Non étendu :** le graphe de débit (`diskReadHistory`, `diskWriteHistory`,
échelle log/linéaire et miroir/empilé réglables), l'usage par montage
(`mounts`/`networkMounts` filtrés par `mounts`), l'arrondi à la dizaine et
l'unité adaptative des montages sont présents par défaut. Les débits alimentent
aussi le graphe DISK même sans étendu ; seul l'affichage des lignes E/S, PSI et
processus est conditionné.

### 3.9 `net` — Réseau / Network

**Choix étendu :** oui. **Défaut :** barre `true`, bureau `false`.

| Élément affiché | Propriété(s) `SystemMetrics` | Format / unité | Provenance / calcul | Conditions et surface |
| --- | --- | --- | --- | --- |
| Ligne `Passerelle IP` / `IP Gateway` | `gatewayV4` | IPv4 masquée par `masked()` (chiffres remplacés par `•` si `maskAddresses`), ou `--` si vide | `/proc/net/route` : route par défaut (`00000000`, drapeau `RTF_UP`, plus petite métrique, hors `lo`), hexadécimal little-endian converti en IPv4 | Affichée si `showExtended` dans la table d'interface (après LAN et WAN). Barre et bureau. |
| Ligne `iface` | `networkInterface` | Nom brut de l'interface (non masqué) | Interface de la route par défaut : IPv4 prioritaire, repli sur `/proc/net/ipv6_route` si pas d'IPv4 ; mise à jour sur changement de lien NetworkManager, tick lent et ouverture de l'infobulle | Affichée si `showExtended` dans la table d'interface. Barre et bureau. |
| Ligne `Puissance` / `Power` (Wi-Fi) | `wifiLevel` | `NN dBm` (entier arrondi) si `wifiLevel < 0`, sinon `--` | `/proc/net/wireless` : niveau de l'interface active (3e champ après le `:`), avec repli sur le champ `signal` de `iw dev <iface> link` dans `wifi-freq.sh` | Affichée si `showExtended && metrics.activeWifi` (lien Wi-Fi porté par l'interface par défaut). Barre et bureau. |
| Drapeau pays de la ligne WAN sur bureau | `wanCountry` via `WAN` / `wanIp` | Drapeau emoji avant l'adresse WAN ; sur bureau seul, il n'apparaît qu'en vue étendue (`wanPlain = wanEnabled && !(desktop && !showExtended) ? wanFlag : ""`) | `scripts/wan-lookup.sh` (ipinfo.io) seulement si `wanLookup` activé et widget demandeur ; cache 5 min | La ligne WAN elle-même est par défaut sur les deux surfaces ; seul le drapeau est ajouté par l'étendu sur bureau. |
| Disposition de la table d'interface sur bureau | — | Vue étendue : une entrée par ligne, libellé au bord gauche, valeur au bord droit (table étalée à la largeur du bloc) ; vue par défaut : grille deux colonnes (LAN/WAN appariés, SSID/Bande appariés) | `netTooltip` branche `desktop && !showExtended` vs `desktop` étendu | Barre : une entrée par ligne dans les deux vues. |
| Section `proc` — trafic TCP par processus | `networkProcRows` (`name,pid,uid,count,connections,rxKib,txKib`, plafonné à `processLimit` : 1–30, 10 par défaut) | Titre `Proc` ; même grille PID / Processus / descendant / montant / Utilisateur que la table `proc (user)` de DISK ; `< 1 KiB/s` (espace fixe pour un débit non nul sous 1 Kio/s), `--` pour zéro ; nom tronqué à 15 cellules | `scripts/net-procs.py` : compteurs d'octets des sockets `ss -tineH` (`bytes_sent`/`bytes_received`) + inodes de sockets dans `/proc/<pid>/fd` ; les sockets illisibles retombent sur le libellé de cgroup et l'uid de `user-<uid>.slice` / `user@<uid>.service` ; QML transforme les relevés en Kio/s ; UDP/QUIC non attribué | Affichée si `showExtended` et lignes présentes, après les lignes d'interface ; collecteur lancé seulement quand NET étendu est survolé/exposé (chauffe 250 ms puis tick rapide). Barre et bureau. |

**Non étendu (et écarts avec d'anciens résumés) :**

- `LAN` (`ifaceIpv4`), `WAN` (`wanIp`/`wanCountry`) et `SSID` (`wifiSsid`)
  sont des lignes par défaut.
- `Bande` / `Band` (`wifiFreqMhz` formaté `2 GHz` / `5 GHz` / `6 GHz` selon
  `formatBand`) est une ligne **par défaut** dès que le lien est Wi-Fi ; elle
  n'est pas réservée à l'étendu malgré certains résumés.
- La ligne `latence` / `latency` (`pingMs` vers `gatewayV4`, ou
  `externalPingMs` vers `ping.omacom.io` si `externalPing` est activé) est
  affichée dès que la capacité `hasPing` est vraie, **sans** dépendre de
  Données étendues. La sonde externe est une option séparée ; l'échantillonnage
  ping suit `hasPing && netReads` et `externalPing`.
- Les débits (`networkRxKib`, `networkTxKib`), cumuls de session
  (`networkRxSessionKb`, `networkTxSessionKb`, persistés par
  `net-session.sh` avec `boot_id`), graphe NET, masquage d'adresses
  (`maskAddresses`) et réglages d'échelle, de miroir et de tracé sont
  indépendants.
- `wifiDetailEnabled` est armé par `netReads` (survol NET ou bureau NET
  exposé) même sans étendu, car SSID et bande sont par défaut.

### 3.10 `temp` — Capteurs / Sensors

**Choix étendu :** **non** (absent de `extendedModuleKeys` ; aucun
`ctx.showExtended` dans `tempTooltip`). Aucune ligne, colonne ou section n'est
ajoutée par Données étendues, sur aucune des deux surfaces.

**Rappel de ce que la source affiche par défaut (non étendu) :**

- Graphe du capteur le plus chaud (`tempHistory`, échelle absolue ou pic de
  fenêtre selon `graphScale` ; l'historique conserve les lectures sous zéro
  et au-dessus de 100 °C, bornées à -200..300 °C, et les trace plutôt que de
  les écrêter à l'échelle). En mode signé, le cadre part de 0–100 °C : le
  plancher descend à la dizaine sous la lecture la plus froide quand elle est
  négative (`min(0, floor(min / 10) * 10)`), le haut absolu s'étend à la
  dizaine suivante quand une lecture dépasse 100 °C
  (`max(100, ceil(peak / 10) * 10)`), et le haut automatique vaut
  `max(10, ceil(peak / 10) * 10)`, ou 0 pour un pic non positif puis relevé à
  plancher + 10.
- Liste des températures `temperatures[]` (`celsius`, `sensor`, `key`), triée
  du plus chaud au plus froid, après filtrage par capteurs masqués
  (`hiddenSensors`) et renommage (`sensorNames`), provenant de
  `scripts/temperature.sh` (`/sys/class/hwmon` et `/sys/class/thermal`).
- Liste des ventilateurs `fans[]` (`name`, `rpm`, `key`), même source ;
  un ventilateur à 0 rpm reste listé (atténué).
- Sur bureau : appariement deux lignes par ligne, noms tronqués à 12
  caractères, et limite `desktopSensorCount` des capteurs les plus chauds ;
  sur barre : une ligne par capteur, nom complet.
- Ces réglages (sélection, renommage, nombre sur bureau) sont des options
  propres aux Capteurs, pas Données étendues.

### 3.11 `power` — Puissance / Power

**Choix étendu :** oui. **Défaut :** barre `true`, bureau `false`.

Bloc **batterie** (seulement si `hasBattery`) :

| Élément affiché | Propriété(s) `SystemMetrics` | Format / unité | Provenance / calcul | Conditions et surface |
| --- | --- | --- | --- | --- |
| `Débit lissé (15 min)` / `Smoothed rate (15 min)` | `powerAverageW` | `x.x W` (une décimale) ; `--` atténué si la valeur est nulle | Moyenne exponentielle à constante de temps 15 min du flux du pack (`outW + inW` ; `packW = abs(batteryPowerNowW)` si non nul, sinon `abs(batteryPowerW)`), recalculée au tick rapide ; remise à zéro au changement secteur/charge | Affiché si `showExtended` **et** `!packIdle`, où `packIdle = batteryPlugged && !batteryCharging` (branché et pas en charge). Omis quand le pack est au repos sur secteur. Barre et bureau. |
| `Autonomie estimée` / `Estimated runtime` | `batteryEstimateHours`, `batteryEnergyWh`, `powerAverageW` | `formatDuration(heures × 3600)` → `Xh YYm` ou `Ym` ; `--` atténué si ≤ 0 | `batteryEnergyWh` = UPower `energy` (Wh) ; `batteryEstimateHours = (!batteryPlugged && batteryEnergyWh > 0 && powerAverageW > 0.5) ? batteryEnergyWh / powerAverageW : 0` | Affiché si `showExtended` et `!packIdle` (donc aussi en charge, où il vaut `--` atténué puisque `!batteryPlugged` est faux). Omis au repos secteur. Barre et bureau. |
| `Température` / `Temperature` | `batteryTemperatureC`, repli `temperatures[]` | `N°C` (arrondi entier) | `/sys/class/power_supply/<nativePath>/temp` (dixièmes de °C ÷ 10) lu toutes les 60 s ; si ≤ 0, premier capteur `temperatures` dont le `sensor` contient `batt` (insensible à la casse) | Affiché si `showExtended` et valeur > 0 ; sinon ligne omise. Reste affiché même au repos secteur. Barre et bureau. |
| `Énergie max` / `Max energy` | `batteryEnergyCapacityWh` | `x.x Wh` (une décimale) ; `--` si ≤ 0 | UPower `energyCapacity` (`EnergyFull`) du périphérique batterie de détail, en Wh | Affiché si `showExtended` et `hasBattery`. Reste affiché au repos secteur. Barre et bureau. |
| `Cycles` | `batteryCycles` | Entier ; `--` si ≤ 0 | `/sys/class/power_supply/<nativePath>/cycle_count`, lu à l'ouverture du chemin puis rafraîchi toutes les heures | Affiché si `showExtended` et `hasBattery`. Reste affiché au repos secteur. Barre et bureau. |
| `Santé` / `Health` | `batteryHealth` | `N%` (arrondi entier) ; `--` si ≤ 0 | UPower `healthPercentage` du périphérique batterie de détail | Affiché si `showExtended` et `hasBattery`. Reste affiché au repos secteur. Barre et bureau (sert aussi au seuil d'alerte batterie, hors étendu). |

Bloc **machine** (`hasPowerRail` ou au moins une luminosité disponible) :

| Élément affiché | Propriété(s) `SystemMetrics` | Format / unité | Provenance / calcul | Conditions et surface |
| --- | --- | --- | --- | --- |
| `Écran` / `Screen` | `screenBrightnessPercent` (`screenBrightnessRaw`, `screenBrightnessMax`) | `N%` arrondi entier, borné 0–100 | `100 × raw / max`, chemins découverts par `brightness-paths.sh` : premier `/sys/class/backlight/*/brightness` et son `max_brightness` | Affiché si `showExtended` et `hasScreenBrightness` (chemin présent et max > 0). Barre et bureau. |
| `Clavier` / `Keyboard` | `keyboardBrightnessPercent` (`keyboardBrightnessRaw`, `keyboardBrightnessMax`) | `N%` arrondi entier, borné 0–100 | Même calcul ; premier `/sys/class/leds/*kbd*backlight*/brightness` et son `max_brightness` | Affiché si `showExtended` et `hasKeyboardBrightness`. Barre et bureau. |

**Disposition et conditions du bloc machine :**

- Les lignes écran et clavier partagent une seule ligne si les deux sont
  présentes (grille commune avec Total/Chargeur : Écran sous Total, Clavier
  sous Chargeur, valeurs alignées sur la même colonne) ; une seule ligne sinon.
- Le bloc machine existe pour les seules luminosités sur une machine sans rail
  SMC ; l'infobulle Puissance n'est disponible que si `hasBattery ||
  hasPowerRail || hasBrightness`.
- Les luminosités sont relues toutes les 5 s par FileView dès que
  `hasBrightness` est vrai (découverte au démarrage, reprise si un chemin
  disparaît).
- Sur bureau, la vue batterie par défaut replie les lignes batterie en une
  ligne (`Batt. depuis … (N%)` / `Autonomie …` ou `Pleine dans …`), alors que
  la vue étendue affiche les lignes complètes décrites ci-dessus.

**Non étendu — puissance CPU :** lorsque `/sys/class/powercap/intel-rapl:0/energy_uj` est lisible, PUISSANCE affiche une ligne **Puissance CPU** (`raplPowerW`, une décimale W, `--` avant la première base) dans le bloc machine, indépendamment de Données étendues ; le wrap-around est géré via `max_energy_range_uj`.

**Non étendu :** l'état batterie, le temps restant, la durée depuis le dernier
changement secteur/charge, le graphe de flux du pack, les rails machine
`Total` (`systemPowerW`) et `Chargeur` (`acInputPowerW`, lus par FileView dans
`/sys/class/hwmon/hwmon*/power*_input` avec correspondance souple des
libellés), le graphe machine et le titre du widget sont indépendants de
Données étendues. La puissance instantanée du pack n'a pas de ligne dédiée :
c'est le dernier échantillon du graphe.

### 3.12 `alerts` — Alertes / Alerts

**Choix étendu :** **non** (absent de `extendedModuleKeys` ; aucun
`ctx.showExtended` dans `alertsTooltip`). Aucun champ étendu sur aucune
surface.

**Rappel de ce que la source affiche par défaut (non étendu) :**

- Dépendances requises manquantes (`missingRequiredDeps`, `scripts/deps.sh`).
- Unités systemd en échec, système puis utilisateur (`failedSystemUnits`,
  `failedUserUnits`, `scripts/alerts.sh`, `systemctl --failed`), 15 noms max
  par section et ligne `… N more failed unit(s)` au-delà.
- Zombies (`zombieAlerts` : `pid`, `name`, `age`, `parentPid`, `parentName`,
  triés du plus ancien au plus récent, 15 max, ligne de reste au-delà).
- Alertes métriques activées sur seuils et durée (`alertSettings` / `alertAge`) :
  disque (`diskAlert`), RAM (`memoryAlert`), santé batterie
  (`batteryHealthAlert`), CPU (`cpuAlert`), charge (`loadAlert`), chacune avec
  sa valeur `%` et la ligne `Déclencher après N s` / `Raise after N s` quand
  une alerte métrique ou des zombies sont affichés.
- L'âge de déclenchement (`alertAge`) et les seuils (`alertDisk`,
  `alertMemory`, `alertBattery`, `alertCpu`, `alertLoad`) sont des réglages
  indépendants des Données étendues.

---

## 4. Tableau récapitulatif des propriétés étendues

| Source | Propriétés `SystemMetrics` lues par le rendu étendu |
| --- | --- |
| `uptime` | — (mode normal commun : `installEpoch`, `installDate`, `updateDate`) |
| `packages` | `updatesPacmanNames`, `updatesFlatpakNames`, `updatesMiseNames`, compteurs `updates*` pour `… +N` |
| `cpu` | `coreFreqMhz`, `cpuPressure10/60/300`, `kernelPercent` |
| `load` | `cpuPressure10/60/300`, `memoryPressure10/60/300`, `ioPressure10/60/300`, `memoryPressureFull10/60/300`, `ioPressureFull10/60/300` |
| `gpu` | `gpuKind`, `gpuPowerMw` |
| `memory` | `memoryBuffersKb`, `memorySharedKb`, `memoryTotalKb`, `memoryFreeKb`, `memoryCacheKb`, `memoryPressure*`, `memoryPressureFull*`, `kernelTotalKb` |
| `swap` | `swapDevices`, `zramStats`, `hasZswap`, `zswapOriginalKb`, `zswapCompressedKb`, `swapUsedKb`, `swapTotalKb` |
| `disk` | `diskReadKib`, `diskWriteKib`, `ioPressure*`, `ioPressureFull*`, `diskProcesses` |
| `net` | `gatewayV4`, `networkInterface`, `wifiLevel`, `activeWifi`, `wanCountry`/`wanIp` (drapeau seul) |
| `temp` | — |
| `power` | `powerAverageW`, `batteryEnergyWh`, `batteryEstimateHours`, `batteryTemperatureC`, `temperatures`, `batteryEnergyCapacityWh`, `batteryCycles`, `batteryHealth`, `screenBrightnessRaw/Max/Percent`, `keyboardBrightnessRaw/Max/Percent`, `hasScreenBrightness`, `hasKeyboardBrightness`, `hasBattery`, `hasPowerRail`, `batteryPlugged`, `batteryCharging` |
| `alerts` | — |

---

## 5. Écarts vérifiés entre code et résumés plus anciens

Points à garder en tête lors d'une relecture de `README*` ou de commentaires :

1. **`load` a bien un bloc étendu** (PSI `some`/`full`) et figure dans
   `extendedModuleKeys` ; l'ancien commentaire de `SettingsPanel.qml` disant
   le contraire est obsolète.
2. **`uptime`, `temp` et `alerts` n'ont aucun champ étendu** et n'apparaissent
   pas dans le sous-menu Données étendues. L'infobulle `uptime` est la même
   sur les deux surfaces : `Current date`, `Time since install`, `Install
   date`, `Last update` ; le temps depuis le démarrage est déjà dans la
   valeur/titre du module.
3. **NET :** la bande Wi-Fi (`Band`) et la ligne de latence (`gateway` /
   `ping.omacom.io`) sont **par défaut** dans le code actuel ; l'étendu ajoute
   `IP Gateway`, `iface`, `Power` (Wi-Fi dBm) et la table `proc` par processus
   (TCP seulement), plus le drapeau pays WAN sur bureau étendu et la
   disposition bureau une ligne par entrée. Le WAN et son adresse restent par
   défaut (option `wanLookup` séparée).
4. **GPU :** toutes les mesures GPU (puissance, température, VRAM, VRAM UMA,
   VRAM UMA max) tiennent dans une seule section `data` ; l'étendu
   ajoute `Power` et `Température` (quand exposées) et la table `proc` par
   carte (DRM `fdinfo`/`nvidia-smi pmon`).
5. **RAM :** la colonne `htop` est **réservée à la barre** ; le bureau étendu
   affiche Tampon/Partagée et PSI mais pas de colonne htop. Les lignes noyau
   CPU/RAM et la table E/S par processus sont affichées sur les deux surfaces
   (`withProcesses` vaut vrai pour la barre et le bureau).
6. **CPU :** les fréquences par cœur ne sont dessinées qu'en mode d'affichage
   **Texte** ; le mode **Pulse** affiche les barres de cœur sans les MHz, même
   étendu activé.
7. **SWAP dans RAM :** la section répétée sous RAM suit le drapeau étendu du
   module **Swap**, pas celui de la RAM ; sans titres, chaque ligne de pool
   porte son nom en préfixe.
