# Instructions agents — YASSM

## Pièges connus

### Largeur d'infobulle auto-référente (incident DISK)

Ne jamais mesurer une ligne d'infobulle avec une fonction ad hoc qui compte
les marqueurs internes (`\u0001-\u001F`, `\uE000`/`\uE001` pour les PID,
`\uE006`/`\uE007` pour la clé d’action cachée, `\uE008`/`\uE009` pour
le lien WAN cliquable, `\uE00A` pour une ligne en italique,
`\uE002`/`\uE003` pour les points de montage, `\uE004`/`\uE005` pour la
légende du graphe, `\uE00B` pour une ligne de graphe structuré `StatsChart`
dont la largeur réservée précède le `:`) comme des cellules visibles. Dans `mountsTooltip`, la largeur calculée est réinjectée
dans `ctx.mountsWidth`, qui élargit le bloc au rebuild suivant : chaque marqueur
compté en trop fait grossir l'infobulle à chaque évaluation (l'infobulle DISK
est devenue démesurément large).

Règles à garder :

- mesurer avec `visibleCells()` (ou une fonction qui l'appelle) partout où une
  largeur de ligne est comparée ou renvoyée vers `mountsWidth`/`powerWidth` ;
- ne jamais réinjecter une largeur dans le calcul de cette même largeur si la
  mesure dépend d'une représentation différente de ce qui est affiché ; vérifier
  que `largeur(mesure(ligne)) == largeur(visibleCells(ligne))` au rebuild ;
- les marqueurs de mise en page (contrôle C0, PID `\uE000`/`\uE001`, clé
  d’action `\uE006`/`\uE007` avec son contenu, lien WAN `\uE008`/`\uE009`, italique `\uE00A`,
  points de
  montage `\uE002`/`\uE003`, légende `\uE004`/`\uE005`, ligne de graphe `\uE00B`) doivent être ignorés
  par **toute** mesure de largeur (`visibleCells`, `linesFloor`, etc.) ; tout
  nouveau marqueur private-use doit être ajouté à ces deux fonctions et aux
  tests ;
- garder les gardes de régression : `tests/block-width.test.mjs` vérifie que
  `visibleCells` ignore les marqueurs PID/contrôle, et
  `tests/regressions.test.mjs` vérifie que `mountsTooltip` utilise
  `visibleCells(text)` pour mesurer sa largeur ; `linesFloor` lit aussi la
  largeur réservée d’une ligne `\uE00B<largeur>:<JSON>` sans compter le JSON.

### Propriétés finales de QQuickPopup

Ne pas redéclarer ou masquer une propriété `final` d’un type de base QML
(exemple rencontré : `horizontalPadding` sur `QQuickPopup` dans un wrapper
`ToolTip`) : Qt refuse le composant au chargement avec
`Cannot override FINAL property`, ce qui rend tout écran qui l’importe
indisponible. Renommer la propriété (`textHorizontalPadding`) et vérifier le
journal Quickshell après ajout d’un composant qui étend un contrôle Qt.

### Flag temporaire — surface Settings pré-mappée

`settingsPreMappedSurface` (clé de `shell.json`, boolean, désactivée par
défaut, sans entrée UI) garde la `PanelWindow` de `SettingsPanel.qml` mappée
et rendue quand le panneau est logiquement fermé :

- `SettingsPanel.qml` porte l'état logique `panelOpen` (piloté par
  `BarWidget.qml` : `open()`/`close()`, `opened`) distinct de `visible` ;
- `preMapped` vient de `root.settingsPreMappedSurface` via
  `prepareSettingsPanel()` ;
- fermé : carte `opacity: 0`, `mask: Region { item: null }`,
  `WlrLayershell.keyboardFocus: WlrKeyboardFocus.None`, backdrop inactif ;
- ouvert : carte `opacity: 1`, masque sur le backdrop, focus
  `OnDemand`.

C'est un flag de validation temporaire : ne pas le passer par défaut ni le
supprimer avant d'avoir confirmé sur plusieurs jours l'absence de régression
d'input, de focus et de coût au repos. En cas de souci, repasser la clé à
`false` dans `shell.json` suffit.

**À retirer juste avant la publication :**

- [ ] propriété `settingsPreMappedSurface` et `entry.settingsPreMappedSurface`
  dans `BarWidget.qml` ;
- [ ] passage de `preMapped` vers `SettingsPanel.qml` et la logique de surface
  masquée associée ;
- [ ] tests `bar-audit` / `regressions` correspondants ;
- [ ] mentions dans `AGENTS.md` et `CHANGELOG.md`.
