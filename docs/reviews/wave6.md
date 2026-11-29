# Relecture Roomcraft (vague 6)

- Commit relu : `236ce08908a988e46c177c682c9e516369e603da`
- Périmètre relu : `docs/interaction-checklist.md` et `Sources/RoomcraftApp/**` (`Plan`, `ThreeD`, `Shell`, `Furniture`, `Preferences`, `Shared`), avec vérification ponctuelle de `Sources/RoomcraftCore/**`.

## Liste de contrôle

| Point | Statut | Fichier:ligne | Ce qui manque |
| :--- | :--- | :--- | :--- |
| Clic = sélectionner l'élément sous le curseur (`meuble > porte/fenêtre > mur > pièce > cote > texte`), clic vide = tout désélectionner | PARTIEL | `PlanGeometryHelpers.swift:604-687`, `PlanDragController.swift:257-299`, `Orbit3DView.swift:954-970,1209-1224` | En plan 2D, `hitTest` teste `label` (texte) et `dimensionLine` (cote) avant `wall` et `room`. En vue 3D, un clic sur un meuble groupé sélectionne la pièce feuille au lieu du groupe parent. |
| Maj-clic ET Cmd-clic = ajouter/retirer l'élément de la sélection (éléments sans rapport autorisés) | PARTIEL | `PlanDragController.swift:219,269-277`, `Orbit3DView.swift:379-384,954-970` | Complet en plan 2D. En vue 3D, un double-clic rapide avec Maj ou Cmd déclenche `onDoubleClick` qui remplace la sélection au lieu d'ajouter/retirer. |
| Plan 2D, mode Sélection : glisser depuis le vide = rectangle de sélection (bord pointillé accent, fond accent 10 %), sélection en direct, Maj/Cmd ajoute, défilement auto près du bord | OK | `PlanDragController.swift:278-292,479-559`, `PlanCanvasView.swift:409-426`, `PlanEditorView.swift:257-259,631-649` | — |
| Glisser un élément non sélectionné = le sélectionner puis le déplacer ; glisser un élément sélectionné = déplacer toute la sélection | OK | `PlanDragController.swift:295-363,1060-1062` | — |
| Un clic ne devient un glisser qu'après 3 px de mouvement | OK | `PlanDragController.swift:535-536,570-571,732-733`, `Orbit3DView.swift:350,404` | — |
| Survol : contour léger de l'élément sous le curseur et curseur adapté | PARTIEL | `PlanDragController.swift:154-191`, `PlanCanvasView.swift:319-407`, `PlanEditorView.swift:661-722`, `Orbit3DView.swift:434-438` | Complet en plan 2D ; absent en vue 3D (`OrbitSCNView` n'affiche ni contour de survol ni curseur adapté hors mode Visite). |
| Échap : annule le geste ou le tracé en cours, sinon vide la sélection | BUG | `PlanEditorView.swift:484-498`, `PlanDrawingController.swift:81-86`, `Orbit3DView.swift:494-550` | En plan 2D, `handleEscape` valide et crée la chaîne de murs (`commitWallChain`) si >= 2 points sont posés au lieu d'annuler le tracé. En vue 3D (Aérienne/Dessus/Face), Échap ne vide pas la sélection. |
| La sélection est partagée en direct entre le plan, la vue 3D et l'inspecteur | PARTIEL | `HomeStore.swift:44,94-96`, `Orbit3DView.swift:1196-1202,1216-1223`, `PlanInspectorView.swift:23-60` | Cassé pour les `furnitureGroup` : `Orbit3DView` ne connaît que les id feuilles, et `HomeStore.refresh()` efface les id de groupe de `selection` après toute édition/annulation. |
| Clic droit sur un élément (plan 2D) : sélection d'abord puis menu complet (Modifier..., Couper, Copier, Coller, Dupliquer, Supprimer, Grouper, Dissocier, Pivoter 90°, Modifier ce meuble, Afficher dans la vue 3D) | PARTIEL | `PlanEditorView.swift:724-823`, `PlanInteractionView.swift:250-253,320-324` | Complet sauf sur une cote (`dimensionLine`) où « Modifier... » est grisé faute de prise en charge dans `PlanEditableElement` ; « Afficher dans la vue 3D » ouvre la fenêtre sans centrer si le réglage de centrage est désactivé. |
| Clic droit dans le vide (plan 2D) : Coller, Tout sélectionner, Ajuster la vue, modes de création | OK | `PlanEditorView.swift:823-854` | — |
| Clic droit Vue 3D : Modifier..., Supprimer, Centrer la vue ici, Sélectionner dans le plan | BUG | `Orbit3DView.swift:986-1046` | L'action « Modifier... » (`1004-1006`) appelle seulement `openPlanSelecting([elementId])` sans ouvrir la feuille d'édition, faisant doublon avec « Sélectionner dans le plan ». |
| Clavier : flèches 1 cm (Maj 10 cm), Supprimer et Retour arrière, Cmd-A/C/X/V/D/G/Maj-Cmd-G | PARTIEL | `PlanInteractionView.swift:336-419`, `RoomcraftCommands.swift:99-150`, `Orbit3DView.swift:494-550` | Complet en plan 2D (sauf perte de sélection d'un groupe lors de frappes rapides aux flèches). En vue 3D, Retour arrière/Supprimer et `Cmd-A/C/X/V/D/G/Maj-Cmd-G` sont inactifs (`planActions == nil`). |
| Lettres des modes (`V` ou `Échap`, `H`, `W`, `R`, `D`, `T`) sans modificateur, ignorées quand un champ texte a le focus | OK | `PlanInteractionView.swift:370-416` | — |
| `Cmd +` / `Cmd -` / `Cmd 0` : zoom avant, arrière, ajuster | PARTIEL | `PlanInteractionView.swift:351-364`, `RoomcraftCommands.swift:176-200`, `Orbit3DView.swift:540-547` | Complet en plan 2D. En vue 3D, `Cmd 0` reste grisé (`planActions == nil`) au lieu de réinitialiser la vue, et `OrbitSCNView` ne gère pas `=`/`performKeyEquivalent` pour `Cmd +` sur clavier AZERTY. |
| `Cmd-N`, `Cmd-O`, Ouvrir récent | OK | `RoomcraftCommands.swift:28-54`, `AppCoordinator.swift:233-314` | — |
| `Cmd-S` (Enregistrer sous si sans titre), `Maj-Cmd-S` | BUG | `RoomcraftCommands.swift:72-82`, `AppCoordinator.swift:317-367`, `AutosaveController.swift:47-50`, `Sh3dDocument.swift:57-59` | `Cmd-S` et `Maj-Cmd-S` fonctionnent, mais `AutosaveController` ré-enregistre en boucle les plans déjà sauvegardés (et les sans-titres dans `/tmp`) et incrémente `revision` sans actualiser `savedRevisions`. |
| `Cmd-W` fermer la fenêtre, `Maj-Cmd-W` fermer le document (propose d'enregistrer) | PARTIEL | `RoomcraftCommands.swift:58-68`, `AppCoordinator.swift:369-419`, `RoomcraftApp.swift:177-222` | `Cmd-W` et `Maj-Cmd-W` demandent confirmation, mais fermer la dernière fenêtre par le bouton rouge de la barre de titre contourne `AppCoordinator` et ferme sans demander d'enregistrer. |
| `Cmd-Q` propose d'enregistrer chaque document modifié | OK | `RoomcraftApp.swift:255-297` | — |
| `Cmd-Z` / `Maj-Cmd-Z` | BUG | `RoomcraftCommands.swift:85-97`, `FurnitureEditorView.swift:114-125` | Le menu global `Édition > Annuler/Rétablir` pointe toujours vers `HomeStore` : `Cmd-Z` annule le plan au lieu du texte dans un champ texte ou au lieu de `FurnitureEditorModel` dans l'éditeur de meuble. |
| `Cmd-virgule` Réglages et `Cmd-1..4` fenêtres | OK | `RoomcraftApp.swift:55-57`, `RoomcraftCommands.swift:257-283` | — |
| Point dans le bouton rouge (`NSWindow.isDocumentEdited`) et icône de fichier dans le titre (`representedURL`) | BUG | `RoomcraftApp.swift:78-83,168-175`, `AppCoordinator.swift:226-231`, `AutosaveController.swift:47-50` | En place, mais le point rouge réapparaît tout seul après le passage d'`AutosaveController` et ne s'efface pas si `Cmd-Z` ramène au même contenu après une première sauvegarde. |
| Trackpad plan 2D : deux doigts déplacer (réglage zoomer), pincer sous curseur, rotation deux doigts, double-tap deux doigts ajuster / 100 % | OK | `PlanInteractionView.swift:163-232`, `PlanEditorView.swift:368-399,859-866`, `PlanDragController.swift:1162-1262` | — |
| Trackpad vue 3D : deux doigts dans tout sens = zoom vers curseur (réglage tourner), glisser (dont 3 doigts) = tourner, Maj+glisser ou clic droit glissé = décaler, pincer = zoom vers curseur | OK | `Orbit3DView.swift:342-487`, `OrbitCameraController.swift:211-413` | — |
| Souris : molette 3D = zoom vers curseur ; 2D défiler (Cmd+molette = zoom, réglage inverser) ; bouton milieu = main | OK | `Orbit3DView.swift:472-478`, `PlanInteractionView.swift:182-197,296-318` | — |
| Chaque geste continu = un seul pas d'annulation | BUG | `PlanInspectorView.swift:477-493`, `FurnitureInspectorView.swift:267-321,367-369,438-440`, `FurnitureEditorView.swift:105-108` | Les gestes sur le canevas 2D font 1 pas, mais glisser le `ColorPicker` de plinthe dans l'inspecteur du plan, ou glisser Rugosité/Métal/`ColorPicker` ou taper dans les champs de l'éditeur de meuble, crée un pas d'annulation à chaque image ou chaque touche. |
| Infobulle sur chaque bouton de barre d'outils avec son raccourci | PARTIEL | `PlanEditorView.swift:147-234`, `Orbit3DView.swift:58-118`, `FurnitureEditorView.swift:101-152` | Présent sur la barre d'outils du plan 2D ; totalement absent dans les barres d'outils de `Orbit3DView` (modes 1-4, Promenade Cmd 3) et `FurnitureEditorView` (Annuler/Rétablir). |
| Valeurs en direct (longueur, angle, cotes) pendant tout déplacement ou tracé | OK | `PlanDragController.swift:608-719,811-819,913-920,1220-1225`, `PlanDrawingController.swift:121-185`, `PlanCanvasView.swift:669-764` | — |
| Les éléments désactivés des menus sont grisés, jamais cachés | OK | `RoomcraftCommands.swift:38-283`, `PlanEditorView.swift:747,771-854`, `Orbit3DView.swift:986-1046` | — |

## Bugs

### 1. Perte de sélection des groupes de meubles après édition, annulation ou flèches rapides
- Gravité : haute
- Fichier : `Sources/RoomcraftApp/Shared/HomeStore.swift:94-96` (et `Sources/RoomcraftApp/Plan/PlanDragController.swift:118-124,1315`)
- Scénario : Je sélectionne un groupe de meubles (`furnitureGroup`) dans le plan 2D, puis je modifie son nom ou sa position dans l'inspecteur (ou j'appuie sur `Cmd-Z`, ou j'enchaîne plusieurs appuis rapides sur une flèche) : `HomeStore.refresh()` intersecte `selection` avec les identifiants de `snapshot` qui ne contiennent que les pièces feuilles, donc le groupe est désélectionné au lieu de rester sélectionné.
- Correctif proposé : Inclure les identifiants de tous les `furnitureGroup` présents dans `document.home` dans l'ensemble `live` de `HomeStore.refresh()`, et retirer le mécanisme partiel `pendingRestoredGroupIds` de `PlanDragController`.

### 2. Désynchronisation des groupes de meubles entre le plan 2D et la vue 3D
- Gravité : haute
- Fichier : `Sources/RoomcraftApp/ThreeD/Orbit3DView.swift:1196-1202,1216-1223,1238-1262` (et `Sources/RoomcraftApp/ThreeD/SceneKitBridge.swift:148-192`)
- Scénario : Je sélectionne un groupe de meubles dans le plan 2D (avec « Vue aérienne centrée sur la sélection » activé ou non) : aucun meuble du groupe ne se met en surbrillance en vue 3D et la caméra ne se centre pas ; inversement, je clique sur un meuble du groupe en vue 3D : `store.selection` reçoit l'id de la pièce feuille au lieu de celui du groupe, cassant le cadre et la dissociation du groupe dans le plan 2D.
- Correctif proposé : Associer chaque `groupId` aux nœuds et matériaux de ses pièces feuilles dans `BuiltScene`, et remonter à `piece.groupPath.first` lors du hit-test 3D quand la pièce appartient à un groupe.

### 3. Sauvegarde automatique ré-enregistre sans cesse, autosauve les sans-titres et rallume le point rouge
- Gravité : haute
- Fichier : `Sources/RoomcraftApp/Preferences/AutosaveController.swift:47-50`, `Sources/RoomcraftApp/Shared/AppCoordinator.swift:226-231`, `Sources/RoomcraftCore/Home/Sh3dDocument.swift:57-59`
- Scénario : J'active la sauvegarde automatique (1 min), j'ouvre un plan, je le modifie et je fais `Cmd-S` (le point rouge disparaît) : au déclenchement du minuteur, `store.isModified` vaut toujours `true`, donc `AutosaveController` ré-enregistre le fichier et incrémente `store.revision` sans mettre à jour `savedRevisions`, ce qui rallume le point rouge et provoque une demande d'enregistrement à la fermeture ; de plus, un nouveau plan non enregistré (`Cmd-N`) est autosauvegardé dans `/tmp`.
- Correctif proposé : Faire filtrer `AutosaveController` avec `AppCoordinator.shared.isStoreDirty` et `!AppCoordinator.shared.isUntitled(store.id)`, puis mettre à jour `savedRevisions[store.id]` après sauvegarde réussie.

### 4. Fermer la dernière fenêtre par le bouton rouge perd l'alerte d'enregistrement et laisse un store fantôme
- Gravité : haute
- Fichier : `Sources/RoomcraftApp/Shell/RoomcraftApp.swift:78-83,177-222`, `Sources/RoomcraftApp/Shell/AppCoordinator.swift:164-175`
- Scénario : Je modifie un document qui n'a qu'une fenêtre ouverte et je clique sur le bouton rouge de fermeture en haut à gauche au lieu d'utiliser `Cmd-W` : la fenêtre se ferme immédiatement sans proposer d'enregistrer, et le `HomeStore` reste en mémoire sans aucune fenêtre tout en restant actif pour `Cmd-S`, `Cmd-1..4` et `Cmd-Q`.
- Correctif proposé : Installer un `NSWindowDelegate` dans `ObserverNSView` implémentant `windowShouldClose(_:)` pour déclencher la confirmation et le nettoyage d'`AppCoordinator` lorsque la dernière fenêtre d'un document est fermée à la souris.

### 5. `Cmd-Z` / `Maj-Cmd-Z` annule le plan au lieu du champ texte ou de l'éditeur de meuble
- Gravité : haute
- Fichier : `Sources/RoomcraftApp/Shell/RoomcraftCommands.swift:85-97`, `Sources/RoomcraftApp/Furniture/FurnitureEditorView.swift:114-125`
- Scénario : Je saisis un texte dans l'inspecteur du plan (ou j'ajoute une planche dans la fenêtre Éditeur de meuble) puis j'appuie sur `Cmd-Z` : le raccourci est intercepté par le menu global `Édition > Annuler` lié à `StoreRegistry.shared.activeStore`, ce qui annule la dernière opération du plan 2D (ou ne fait rien si le plan n'a pas d'historique) au lieu d'annuler la frappe ou l'action sur le meuble.
- Correctif proposé : Router `Cmd-Z`/`Maj-Cmd-Z` vers l'`UndoManager` du `firstResponder` quand `isEditingText` est vrai, et exposer un `FocusedValue` pour l'éditeur de meuble afin que le menu commande `FurnitureEditorModel.undo()`/`redo()`.

### 6. `Échap` pendant le tracé de murs crée les murs au lieu d'annuler le tracé
- Gravité : haute
- Fichier : `Sources/RoomcraftApp/Plan/PlanDrawingController.swift:81-86`, `Sources/RoomcraftApp/Plan/PlanEditorView.swift:489-492`
- Scénario : En outil Murs (`W`), je clique pour poser deux sommets ou plus puis j'appuie sur `Échap` pour abandonner mon tracé : `handleEscape` appelle `commitWallChain`, ce qui ajoute les murs au document au lieu d'annuler le tracé en cours.
- Correctif proposé : Retirer l'appel à `commitWallChain` de `PlanDrawingController.handleEscape` pour que `Échap` se limite à `resetAll()` (la validation restant sur le double-clic ou la fermeture de boucle).

### 7. Clic droit « Modifier... » en vue 3D n'ouvre pas la feuille d'édition
- Gravité : moyenne
- Fichier : `Sources/RoomcraftApp/ThreeD/Orbit3DView.swift:1004-1006`
- Scénario : En vue 3D, je fais un clic droit sur un mur ou un meuble et je clique sur « Modifier... » : la fenêtre Plan 2D passe au premier plan avec l'élément sélectionné (identique à « Sélectionner dans le plan »), mais aucune boîte de dialogue de modification ne s'ouvre.
- Correctif proposé : Déclencher l'ouverture de `PlanEditElementSheet` dans `PlanEditorView` pour l'identifiant demandé (via un état publié sur `HomeStore` ou `AppCoordinator`) lors du clic sur « Modifier... » en vue 3D.

### 8. Ordre de sélection au clic 2D inversé pour textes et cotes devant murs et pièces
- Gravité : moyenne
- Fichier : `Sources/RoomcraftApp/Plan/PlanGeometryHelpers.swift:604-687`
- Scénario : Je clique sur un mur ou une pièce dans le plan 2D à un endroit recouvert par une étiquette texte ou une ligne de cote : c'est le texte ou la cote qui est sélectionné au lieu du mur ou de la pièce (`meuble > porte/fenêtre > mur > pièce > cote > texte`).
- Correctif proposé : Placer les tests de collision des murs et des pièces avant ceux des étiquettes (`labels`) et lignes de cote (`dimensionLines`) dans `PlanGeometryMath.hitTest`.

### 9. Curseurs, sélecteurs de couleur et champs de l'inspecteur créent un pas d'annulation par image ou touche
- Gravité : moyenne
- Fichier : `Sources/RoomcraftApp/Plan/PlanInspectorView.swift:477-493`, `Sources/RoomcraftApp/Furniture/FurnitureInspectorView.swift:267-321,367-369,438-440`, `Sources/RoomcraftApp/Furniture/FurnitureEditorView.swift:105-108`
- Scénario : Je fais glisser le `ColorPicker` d'une plinthe dans l'inspecteur du plan (ou un curseur Rugosité/Métal, un `ColorPicker` ou la saisie de « 120 » dans l'éditeur de meuble) : chaque image du glissement ou chaque caractère saisi pousse une entrée distincte dans la pile d'annulation au lieu d'un seul pas pour tout le geste.
- Correctif proposé : Ne valider les champs texte/numériques qu'à `onSubmit` ou perte de focus, et regrouper les mutations continues des `Slider` et `ColorPicker` en un seul état d'annulation à la fin de l'édition.

### 10. Annuler/Rétablir dans l'éditeur de meuble laisse la valeur périmée affichée dans le champ focalisé
- Gravité : moyenne
- Fichier : `Sources/RoomcraftApp/Furniture/FurnitureInspectorView.swift:362-366,433-437`
- Scénario : Dans l'inspecteur de l'éditeur de meuble, je tape une nouvelle largeur dans un champ numérique qui garde le focus, puis je clique sur le bouton « Annuler » de la barre d'outils : la géométrie 3D revient à l'ancienne largeur, mais le champ texte garde la valeur annulée à cause de `if !isFocused`.
- Correctif proposé : Resynchroniser les champs lors d'un changement de révision d'historique (`undoStack`/`redoStack`) ou retirer le focus du champ au moment d'exécuter `undo()`/`redo()`.

### 11. Menus `Édition > Modifier...` et `Pivoter de 90°` activés à tort selon le type d'élément sélectionné
- Gravité : moyenne
- Fichier : `Sources/RoomcraftApp/Shell/RoomcraftCommands.swift:153-161`, `Sources/RoomcraftApp/Plan/PlanEditorView.swift:612-616`, `Sources/RoomcraftApp/Plan/PlanTypes.swift:159-175`
- Scénario : Je sélectionne une ligne de cote (`dimensionLine`) ou un mur dans le plan 2D : `Édition > Pivoter de 90°` reste activé (et `Édition > Modifier...` reste activé sur une cote), mais cliquer dessus ne fait rien.
- Correctif proposé : Exposer `canModify` (ou ajouter la prise en charge des cotes dans `PlanEditableElement` et `PlanEditElementSheet`) et `canRotate90` dans `PlanCommandActions` afin de griser les entrées sans effet.

### 12. Menu `Édition > Coller` reste grisé dans une deuxième fenêtre Plan après copie dans une autre fenêtre
- Gravité : moyenne
- Fichier : `Sources/RoomcraftApp/Plan/PlanEditorView.swift:583-599`
- Scénario : J'ouvre deux documents A et B, je copie un meuble dans la fenêtre Plan de A puis je clique dans la fenêtre Plan de B : `Édition > Coller` reste grisé dans le menu car `pasteboardRevision` n'a été incrémenté que dans le contrôleur de A et le changement de fenêtre interne ne déclenche pas `didBecomeActiveNotification`.
- Correctif proposé : Centraliser `pasteboardRevision` dans `AppCoordinator` ou écouter `NSWindow.didBecomeMainNotification` dans `PlanEditorView` pour recalculer `planActions`.

### 13. `AppCoordinator.isEditingText` en retard à l'ouverture de l'éditeur de texte flottant (`T`)
- Gravité : moyenne
- Fichier : `Sources/RoomcraftApp/Shell/AppCoordinator.swift:75-95`, `Sources/RoomcraftApp/Shell/RoomcraftCommands.swift:286-304`, `Sources/RoomcraftApp/Plan/PlanEditSheets.swift:622-665`
- Scénario : Sans sélection sur le plan et avec du texte simple dans le presse-papiers, je choisis l'outil Texte (`T`) et je clique sur le plan pour ouvrir `InlineLabelEditorOverlay` : le champ prend le focus après le `Task` déclenché par `leftMouseDown`, donc `isEditingText` reste `false` et `Édition > Coller` reste grisé tant que je n'ai pas pressé une touche.
- Correctif proposé : Observer `firstResponder` (ou déclencher `AppCoordinator.shared.refreshWindowAndResponderState()` après la prise de focus dans `InlineLabelEditorOverlay.onAppear`).

### 14. Vue 3D : `Échap`, survol et `Maj + double-clic` incomplets
- Gravité : moyenne
- Fichier : `Sources/RoomcraftApp/ThreeD/Orbit3DView.swift:379-384,434-438,494-550`
- Scénario : En vue 3D (Aérienne/Dessus/Face), j'appuie sur `Échap` pour désélectionner, je survole un élément, ou je double-clique vite en maintenant `Maj` sur un deuxième élément : `Échap` et le survol n'ont aucun effet, et le double-clic avec `Maj` remplace toute la sélection au lieu de l'ajouter/retirer.
- Correctif proposé : Traiter `keyCode == 53` dans `OrbitSCNView.keyDown` pour vider `store.selection`, appeler `onClick` plutôt que `onDoubleClick` quand `Shift` ou `Cmd` est enfoncé, et ajouter la détection de survol dans `OrbitSCNView.mouseMoved`.

### 15. Accès concurrent au graphe SceneKit entre le thread de rendu Visite et le `MainActor`
- Gravité : basse
- Fichier : `Sources/RoomcraftApp/ThreeD/WalkController.swift:434-443`, `Sources/RoomcraftApp/ThreeD/Orbit3DView.swift:1150-1156`, `Sources/RoomcraftApp/ThreeD/WalkView.swift:248-255`
- Scénario : Pendant que je suis en mode Visite (fenêtre Promenade ou vue 3D en Visite), une modification du plan depuis la fenêtre 2D ou MCP déclenche `applyBuiltScene` qui retire et ajoute des nœuds à `contentHost` sur le `MainActor` au moment même où `WalkRenderDelegate.renderer(_:updateAtTime:)` appelle `hitTestWithSegment` sur `rootNode` depuis le thread de rendu SceneKit.
- Correctif proposé : Suspendre brièvement `scnView.isPlaying` ou effectuer la permutation de `contentHost` de façon synchronisée avec le cycle de rendu dans `applyBuiltScene`.

### 16. Infobulles absentes dans les barres d'outils Vue 3D et Éditeur de meuble
- Gravité : basse
- Fichier : `Sources/RoomcraftApp/ThreeD/Orbit3DView.swift:58-118`, `Sources/RoomcraftApp/Furniture/FurnitureEditorView.swift:101-152`
- Scénario : Je survole les boutons de la barre d'outils de la vue 3D (Aérienne, Dessus, Face, Visite, Plafonds, Promenade) ou de l'éditeur de meuble (Annuler, Rétablir) : aucune infobulle ni rappel de raccourci ne s'affiche.
- Correctif proposé : Ajouter des modificateurs `.help(...)` décrivant chaque bouton et son raccourci clavier sur les contrôles des barres d'outils de `Orbit3DView` et `FurnitureEditorView`.

### 17. Réglages de plinthes ignorés dans l'inspecteur de mur et `Cmd` ignoré à l'arrêt pendant un tracé
- Gravité : basse
- Fichier : `Sources/RoomcraftApp/Plan/PlanInspectorView.swift:436`, `Sources/RoomcraftApp/Plan/PlanEditorView.swift:469-480`
- Scénario : Je change les valeurs par défaut des plinthes dans Réglages puis j'active une plinthe dans l'inspecteur de mur : il crée une plinthe avec `1.5`, `8.0` et `#FFFFFF` codés en dur au lieu des réglages ; de plus, si je maintiens/relâche `Cmd` sans bouger le curseur pendant un tracé de mur/pièce/cote, l'aimantation de l'aperçu ne se met pas à jour avant le prochain mouvement.
- Correctif proposé : Utiliser `AppPreferences.shared` lors de l'activation d'une plinthe dans `BaseboardEditorSection`, et rafraîchir `drawingController.handleMouseMoved` avec la dernière position connue lors d'`onFlagsChanged`.

### 18. Nettoyage manquant à la fermeture de `PlanEditorView`
- Gravité : basse
- Fichier : `Sources/RoomcraftApp/Plan/PlanEditorView.swift:243-246,888-890`
- Scénario : Je ferme la fenêtre Plan 2D en laissant la vue 3D ouverte : `store.snapshotProviders[.plan]` reste enregistré sur `HomeStore`, et un glisser interrompu par fermeture ne réinitialise pas `dragController` avant la destruction de la vue.
- Correctif proposé : Mettre `store.snapshotProviders[.plan] = nil` et appeler `dragController.cancelActiveGesture()` dans `PlanEditorView.onDisappear`.

### 19. Identifiant périmé dans l'éditeur de meuble après suppression du meuble dans le plan
- Gravité : basse
- Fichier : `Sources/RoomcraftApp/Furniture/FurnitureEditorView.swift:19`, `Sources/RoomcraftApp/Furniture/FurnitureEditorModel.swift:181-184`
- Scénario : J'ouvre « Modifier ce meuble », je supprime ensuite ce meuble dans le plan 2D (ou j'annule sa création avec `Cmd-Z`), puis je clique sur « Mettre à jour le meuble » : l'éditeur tente une mise à jour sur un identifiant disparu et affiche une erreur au lieu de proposer de replacer un nouveau meuble.
- Correctif proposé : Observer `store.revision` dans `FurnitureEditorView` et réinitialiser `model.activePieceId = nil` si la pièce n'existe plus dans le document.
