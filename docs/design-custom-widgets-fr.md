# YASSM — widgets personnalisés

**Statut :** archive de conception, R0 v2 (branche `2.2beta`). Non implémenté en 2.5beta ; les références de lignes ci-dessous datent de la conception et peuvent être obsolètes.
**Public :** le mainteneur du dépôt et l'agent qui l'implémentera.
**Miroir français de `design-custom-widgets.md`.** En cas d'écart entre les deux
versions, **l'anglais fait référence** ; ce fichier existe pour la lecture, pas pour
arbitrer.

La v2 intègre la passe adverse sur la v1 et deux décisions du mainteneur : les widgets
personnalisés sont placés **parmi** les built-in, avec le même glisser-déposer
qu'aujourd'hui, et **la façon dont les données sont collectées ne change pas** — elle
est déjà juste.

## 1. Objectif

Permettre à l'utilisateur de composer des widgets à partir des données que YASSM
collecte déjà :

- un **bloc de barre personnalisé** : icône et valeur, plusieurs champs ;
- un **widget de bureau personnalisé** : icône, texte et/ou valeur en titre, graphes et
  lignes étendues dans le corps.

Les deux se placent parmi les segments et les piles built-in, dans les mêmes listes
ordonnées, avec le glisser-déposer que les réglages offrent déjà.

**Hors périmètre :** changer ce qui est échantillonné ou quand ; un nouveau langage
visuel ; remplacer le constructeur de texte des infobulles ; les thèmes.

## 2. La collecte ne bouge pas (décision)

`lib/SystemMetrics.qml`, les appels `setXUser`, `dataModules`, le compteur `withUser`,
les ticks rapide et lent, les conditions de survol et d'exposition : **rien de tout
cela ne change**.

- Data (`dataModules`) reste l'interrupteur maître : une source cochée échantillonne ;
  décochée, rien d'elle n'est mesuré ni affiché nulle part.
- Les détails coûteux continuent de suivre le survol (infobulle) et l'exposition (pile
  bureau sur ce workspace, non occultée, ni DPMS ni écran de verrouillage).
- Les historiques de graphe continuent de suivre les sources, donc un graphe est
  complet quand il apparaît.

La fonctionnalité n'ajoute donc **aucun sampler, aucun timer, aucune règle
d'échantillonnage**. Elle lit des valeurs déjà collectées — c'est aussi ce qui rend
« aucune régression » démontrable : le code de collecte n'est pas modifié du tout.

## 3. État actuel (vérifié, `fichier:ligne`)

| Fait | Où |
| --- | --- |
| Un seul échantillonneur singleton, propriétés à plat, historiques | `lib/SystemMetrics.qml` |
| Compteur par instance `withUser(users, widget, enabled)` | `lib/SystemMetrics.qml:211` |
| `dataModules`, l'interrupteur maître (« Collection is the master switch ») | `BarWidget.qml:488`, `:2305` |
| Détail conditionné au survol et à `desktopExposure` | `BarWidget.qml:2292`, `:2299` |
| Barre construite depuis `segmentCache` + `segmentOrder`, filtrée par `show*` | `BarWidget.qml:917-1044`, `:1104-1122` |
| Barre vide : `emptyLabel` | `BarWidget.qml:2820` |
| Bureau : une fenêtre par coin, un widget par module, chacun avec son titre | `BarWidget.qml:139-165`, `DesktopWindow.qml:21-31`, `:511-522` |
| Le contenu d'infobulle est un constructeur de lignes texte | `TooltipContent.qml:34` |
| Les listes barre et bureau se réordonnent au glisser-déposer | `SettingsPanel.qml:1104-1127`, `:1161-1200`, `:1259-1365` |
| Réglages : lecture `setting(key, default)`, écriture `updateSetting` → `shell.updateEntryInline` | `BarWidget.qml:2164` |
| Les glyphes sont des Nerd Font choisis par segment (`desktopTitleIcon`, lignes de segment) | `BarWidget.qml` |
| Les tests mêlent assertions statiques sur le QML et évaluation node de `lib/*.js` | `tests/*.test.mjs`, `graph.test.mjs:10-20` |
| La CI lance chaque `tests/*.test.mjs` avec node seul — aucun runtime QML | `.github/workflows/check.yml:49` |
| L'alerte de dépendance manquante s'affiche même Alerts décoché — voulu | `BarWidget.qml:1026-1028` |

## 4. Vocabulaire

- **source** — ce que Data active : `cpu`, `memory`, `load`, `gpu`, `disk`, `net`,
  `temp`, `power`, `uptime`, `packages`, `alerts`, `swap`.
- **champ** — une valeur déjà affichée quelque part : `cpu.percent`, `disk.read`,
  `packages.pending`.
- **LA barre YASSM** — le conteneur que le shell place une fois. Ce n'est *pas* un
  widget : il porte un ensemble ordonné de widgets de barre, chacun **built-in** (un
  segment) ou **personnalisé**, et **il en faut au moins un**. « La barre » ne désigne
  jamais le contenu d'un widget ici.
- **item** — une entrée de cet ensemble ordonné (barre) ou de celui d'un coin (bureau) :
  un **built-in** (segment, bloc de module) ou un **widget personnalisé**.
- **widget personnalisé** — barre : des champs ordonnés dessinés en icône + valeur.
  Bureau : un titre (icône, texte, valeur) et un corps (champs, graphes, blocs).
- **bloc** — le widget existant d'un module : titre, valeur et les lignes étendues que
  `TooltipContent.content()` produit déjà.

## 5. Catalogue — `lib/Catalog.js`

Une seule table, le seul endroit qui sait ce qui peut être affiché. JS pur, testable
en node. Chaque entrée correspond à une valeur que le plugin lit **déjà** et affiche :
aucun champ inventé, aucun nouveau sampler.

```js
{ id: "cpu.percent", source: "cpu", tooltipKey: "cpu",
  labelKey: "catalog.cpu.percent",
  format: "percent",                 // un formateur existant, pas un générique
  forms: ["icon", "value", "iconValue"],
  glyph: "\uF4BC",
  history: "cpuHistory", graph: true }
```

Règles vérifiées par `tests/catalog.test.mjs` :

1. chaque `source` est l'une des douze de `dataModules` ;
2. `format` nomme un formateur existant — le texte de la barre est à largeur fixe et
   conscient des unités (`disk.read` affiche `1M`, pas `1024`), donc un
   `{unit, precision}` générique changerait la sortie ;
3. chaque `history` nomme une propriété existante de `SystemMetrics` ;
4. `tooltipKey` est la clé de segment qu'accepte `TooltipContent.content()`, pour que
   survoler un élément personnalisé ouvre le bon widget ;
5. `labelKey` existe dans **les deux** tables de `lib/I18n.qml`, couvert par le test
   i18n ;
6. les identifiants sont uniques, stables, persistés.

Première livraison, à la granularité déjà affichée : `cpu.percent`, `cpu.kernel`,
`memory.percent`, `memory.used`, `swap.used`, `load.1m|5m|15m`, `gpu.util` (la valeur
brute `gpu`), `gpu.memUser`, `gpu.memKernel` (Kio, comme l'infobulle les imprime),
`disk.read`, `disk.write`, `disk.percent`, `net.rx`, `net.tx`, `net.rxSession`,
`net.txSession`, `temp.max`, `power.watts`, `power.batteryPercent`, `uptime.days`,
`packages.pending`, `packages.installed`, `updates.pacman|flatpak|mise`,
`alerts.failedUnits`.

Pas de `gpu.temp` (l'échantillonneur GPU n'a pas de température), pas de
`gpu.memPercent` (aucun total n'est lu), pas de `alerts.count` (la propriété est un
booléen).

Formateurs nommés par le catalogue et partagés avec le rendu actuel : `percent`,
`rate` (Kio/s à la largeur de la barre), `bytes`, `watts`, `count`, `uptime`,
`capacity`. Chacun existe déjà dans la barre ou dans `lib/Format.qml` ; le catalogue
l'appelle au lieu de redériver du texte.

## 6. Spec — rangée dans `shell.json`

Les deux surfaces sont des **listes ordonnées mêlant built-in et widgets
personnalisés** — les mêmes listes que les réglages réordonnent au glisser-déposer.

```json
"customWidgets": {
  "version": 1,
  "barOrder": [
    { "builtin": "cpu" },
    { "custom": "b1" },
    { "builtin": "memory" }
  ],
  "bar": [
    { "id": "b1", "name": "GPU",
      "elements": [ { "field": "gpu.util", "form": "iconValue", "glyph": "\uF2C8" } ] }
  ],
  "desktopOrder": {
    "top-right":  [ { "builtin": "cpu" }, { "custom": "d1" } ],
    "bottom-left": [ { "builtin": "net" } ]
  },
  "desktop": [
    { "id": "d1", "corner": "top-left",
      "title": { "glyph": "\uF108", "text": "Laptop", "value": "cpu.percent" },
      "elements": [ { "field": "net.rx", "form": "graph", "width": 24 },
                    { "field": "cpu", "form": "block" } ] }
  ]
}
```

- **Clé absente = comportement d'aujourd'hui.** `barOrder` absent → le `segmentOrder`
  courant, inchangé ; `desktopOrder` absent → les `desktopWidgets` actuels et leur
  ordre. C'est ce que vérifie le test de parité.
- **La barre n'est jamais vide** (un widget minimum) ; **le bureau peut l'être** : un
  coin sans item, ou aucun widget de bureau personnalisé, n'ouvre aucune fenêtre.
  Retirer le dernier item de la barre est refusé par l'éditeur (action désactivée, avec
  la raison) et un `barOrder` vide stocké est réparé au chargement en un seul built-in ;
  retirer le dernier widget de bureau est permis et ferme simplement sa fenêtre.
  `emptyLabel` reste le rendu de dernier recours de la barre, pas un état atteignable.
- Les valeurs lues depuis `shell.json` arrivent en QVariantList, où `Array.isArray` est
  faux : chaque lecture normalise comme le font déjà `moduleOrder` et `hiddenSensors`
  (`typeof x.length === "number" && typeof x !== "string"`). Le test de spec couvre le
  rechargement, pas seulement l'état en mémoire.
- Champ ou identifiant personnalisé inconnu : l'item est conservé, rendu désactivé avec
  une raison. Jamais un plantage, jamais une disparition silencieuse.
- Plafonds : 24 éléments par widget personnalisé, 12 widgets personnalisés par surface,
  identifiants de champ ≤ 64 caractères.

## 7. Rendu

Deux renderers, volontairement :

- le **renderer de segment historique** reste tel quel pour les built-in. La parité
  n'est pas atteignable avec un renderer générique unique : texte conditionnel (swap
  absent, net sans lien), échelles d'icône par segment, barre verticale, `emptyLabel` ;
- **`ElementRenderer.qml`** ne dessine que les widgets personnalisés.

| forme | bloc de barre | widget de bureau |
| --- | --- | --- |
| `icon` | glyphe | icône du titre |
| `value` | valeur formatée | valeur du titre |
| `iconValue` | glyphe puis valeur — la forme normale de la barre | icône + valeur du titre |
| `graph` | jamais | graphe braille, largeur en cellules |
| `block` | jamais | le widget du module (titre, valeur, lignes étendues) |

Décidé : **ni graphe ni jauge dans la barre** ; les graphes vivent dans l'infobulle et
le widget de bureau. **La jauge est hors périmètre** — c'est un nouveau langage visuel.

**Barre verticale :** aujourd'hui la barre n'y dessine que l'icône ; un bloc
personnalisé suit cette règle et l'éditeur le dit.

**Infobulle :** survoler un élément personnalisé ouvre l'infobulle de son `tooltipKey` —
la sortie existante de `content()`. Rien n'est redérivé, donc barre et infobulle ne
peuvent pas diverger.

## 8. Réglages — étendre les listes existantes, un seul ordonnancement par surface

Le glisser-déposer qui ordonne segments et modules de bureau aujourd'hui **est**
l'ordonnancement des widgets personnalisés. Il n'y a pas de second éditeur pour la
même surface.

- La liste de barre de `SettingsPanel.qml` accueille les blocs personnalisés comme
  items : une puce avec le nom du widget, déplaçable, avec un bouton d'édition ; plus
  une action « ajouter un bloc personnalisé ».
- Les listes de bureau par coin font de même avec les widgets personnalisés.
- Un nouveau **`CustomWidgetEditor.qml`** (fichier à part — `SettingsPanel.qml` fait
  5 500 lignes et ne doit pas grossir) s'ouvre depuis ces puces : nom, éléments
  (ajouter, ordonner, retirer), sélecteur de champ (seulement les champs dont la source
  est cochée dans Data), sélecteur de forme, glyphe (liste curatorée d'abord, saisie
  libre ensuite), clé de libellé, et pour le bureau le titre (icône, texte, valeur).
- L'éditeur affiche la valeur vive de chaque élément **au cadencement du widget**
  (`refreshInterval`, 1-5 s) — aucun timer ajouté, aucun 1 Hz imposé.
- Un élément dont la source est décochée dans Data apparaît **en attente** : désactivé,
  renvoi vers Data, rien d'affiché — jamais un `0` qui se lirait comme une mesure.
- Seuils : `ThresholdRow.qml` gagne des crochets `readValue`/`writeValue` (les défauts
  gardent le comportement actuel) pour que les seuils par élément ne touchent pas les
  clés globales `percentGreen`.
- L'import/export couvre `customWidgets` comme tout autre réglage.
- « Revenir à la disposition built-in » retire les clés personnalisées et laisse Data
  intact.
- Vacuité : la barre garde au moins un widget (l'action de retrait refuse le dernier,
  avec la raison) ; le bureau peut descendre à zéro, ce qui ferme la fenêtre.

Chaque chaîne passe par `lib/I18n.qml`, EN et FR.

## 9. Performance

La collecte ne change pas, donc le budget porte sur le **rendu** et les **réglages** :

- la configuration par défaut rend exactement ce qu'elle rend aujourd'hui ;
- un bloc personnalisé de N éléments coûte un Repeater et N appels de formateur par
  tick — mesuré avec la méthode par tick de `performance.md`, dans le bruit pour N ≤ 8 ;
- l'éditeur ne tourne qu'ouvert, au cadencement du widget, en lisant des valeurs déjà
  collectées ;
- aucun timer, aucune lecture de fichier, aucun processus ajoutés.

Pour mémoire : `performance.md` ne publie pas le RSS du processus (il dit pourquoi), le
budget s'énonce donc en temps par tick, pas en mémoire.

## 10. Tests

- `tests/catalog.test.mjs` — les six règles, plus « chaque `format` et chaque `history`
  existe ».
- `tests/spec.test.mjs` — absent vs vide, entrelacement built-in/personnalisé,
  identifiants inconnus, plafonds, rechargement QVariantList.
- `tests/order.test.mjs` — « générer depuis l'actuel » reproduit l'ordre de barre et les
  coins d'aujourd'hui ; un ordre mixte fait l'aller-retour.
- `tests/i18n.test.mjs` (étendu) — chaque clé `catalog.*` dans les deux tables.
- Le rendu n'est **pas** un `tests/*.test.mjs` : la CI n'a aucun runtime QML. La sonde
  vit dans `tools/render-check.mjs`, sort en 0 avec « skipped: no QML runtime », et
  produit une PNG que j'inspecte avant de déclarer R3 et R4 terminés.
- `check.sh` vert à chaque commit — et sa liste de tests explicite mise à jour quand un
  test est ajouté, sinon il ne tourne jamais en local.

## 11. Phases

| Phase | Contenu | Terminé quand |
| --- | --- | --- |
| R1 | `lib/Catalog.js` + tests, sans UI, sans changement de rendu | test catalogue vert ; chaque champ adossé à une propriété existante |
| R2 | stockage de la spec, normalisation, lecture de `barOrder`/`desktopOrder` (built-in seuls) | spec absente = aujourd'hui ; ordre mixte aller-retour ; parité verte |
| R3 | bloc de barre personnalisé : `ElementRenderer` + insertion dans l'ordre | barre historique inchangée ; bloc rendu ; PNG hors écran relue |
| R4 | widget de bureau personnalisé : fenêtre, titre, graphe, bloc | piles built-in intactes ; l'occultation coupe toujours le détail |
| R5 | `CustomWidgetEditor.qml`, puces dans les deux listes, i18n, import/export, docs FR/EN, CHANGELOG | porte verte ; coût de rendu mesuré dans le budget ; docs à jour |

Un commit par item, la porte après chacun, aucun push pendant qu'une CI tourne.

## 12. Décisions prises avec le mainteneur

1. **La collecte ne bouge pas.** Les cases Data ne sont ni modifiées ni supprimées, et
   la façon d'échantillonner les sources ne change pas.
2. **Les widgets personnalisés s'ajoutent ; ils ne remplacent pas.** Segments et piles
   built-in restent.
3. **Placement mixte** : un widget personnalisé peut se glisser entre deux built-in sur
   les deux surfaces, ordonné par le même glisser-déposer qu'aujourd'hui.
4. **Plusieurs instances** : plusieurs blocs de barre personnalisés, plusieurs widgets
   de bureau personnalisés.
5. **Formes par surface** : barre = icône et valeur ; bureau = titre (icône, texte,
   valeur) plus graphes et blocs ; graphes aussi dans les infobulles. Ni graphe ni jauge
   dans la barre.
6. **`shell.json`**, et l'import/export couvre `customWidgets`.

## 13. Questions ouvertes

1. Un `block` de bureau = le widget entier du module (titre, valeur, lignes étendues) ou
   seulement ses lignes ? *→ le widget entier : la seule forme qui garde la parité avec
   les widgets de bureau actuels.*
2. Dans la barre, un bloc personnalisé a-t-il son propre séparateur et sa boîte comme un
   segment, ou tient-il dans la boîte de ses voisins ? *→ son propre séparateur, mêmes
   règles.*
3. Seuils : par élément, ou un jeu par widget personnalisé ? *→ par élément.*
4. Un nouveau bloc personnalisé arrive en fin d'ordre de barre, puis se glisse où l'on
   veut ? *→ oui.*
5. Deux champs peuvent-ils partager l'emplacement valeur du titre bureau
   (`42 % / 3,1 GHz`) ? *→ un seul champ pour l'instant.*

## 14. Vocabulaire figé pour la suite du projet

- **LA barre YASSM** est le conteneur. Elle porte des **widgets de barre**, built-in ou
  personnalisés, **au moins un**. Un widget de barre personnalisé est l'un d'eux, jamais
  « la barre ».
- **Un widget de bureau** est une fenêtre à part ; les piles de modules built-in restent
  des fenêtres de même nature. Le bureau en porte **de 0 à N** — zéro est un état
  normal (aucune fenêtre), contrairement à la barre qui en exige au moins un.
- Dans le code, les mots suivent : `barWidgets` est l'ensemble ordonné, `BuiltinSegment`
  et `CustomBarWidget` en sont les deux sortes, et rien qui s'appelle « la barre » n'est
  un widget.

## 15. Risques

- `SettingsPanel.qml` (5 500 lignes) : l'éditeur est son propre fichier ; les listes ne
  gagnent qu'un type de puce.
- `TooltipContent.qml` (2 700 lignes) : les infobulles personnalisées réutilisent
  `content()`, jamais un second constructeur de texte.
- Le piège des deux éditeurs : l'ordonnancement vit dans les listes existantes, donc
  l'éditeur personnalisé ne réordonne jamais la barre lui-même.
- La parité est bornée par ce que le catalogue sait exprimer ; le test revendique
  l'ordre, le glyphe et la forme — pas l'identité au pixel, et le document le dit au
  lieu de promettre l'impossible.
