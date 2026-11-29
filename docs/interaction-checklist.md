# Roomcraft - interactions attendues (Mac natif + parite Sweet Home 3D)

## Selection (plan 2D ET vue 3D)
- Clic = selectionner l'element sous le curseur (meuble > porte/fenetre > mur > piece > cote > texte). Clic dans le vide = tout deselectionner.
- Maj-clic ET Cmd-clic = ajouter/retirer l'element de la selection (elements sans rapport entre eux autorises).
- Plan 2D, mode Selection : glisser depuis le vide = rectangle de selection (bord pointille accent, fond accent 10 %), selection en direct des elements qui touchent le rectangle ; Maj ou Cmd + rectangle = ajoute a la selection ; defilement automatique quand le curseur approche du bord.
- Glisser un element non selectionne = le selectionner puis le deplacer ; glisser un element selectionne = deplacer toute la selection.
- Un clic ne devient un glisser qu'apres 3 px de mouvement (pas de deplacement accidentel).
- Survol : contour leger de l'element sous le curseur et curseur adapte.
- Echap : annule le geste ou le trace en cours, sinon vide la selection.
- La selection est partagee en direct entre le plan, la vue 3D et l'inspecteur.

## Clic droit (ou Ctrl-clic, ou clic a deux doigts) - partout
- Sur un element : il est selectionne d'abord s'il ne l'etait pas, puis menu : Modifier..., Couper, Copier, Coller, Dupliquer, Supprimer, Grouper, Dissocier, Pivoter de 90 degres, Modifier ce meuble (si recette), Afficher dans la vue 3D.
- Dans le vide : Coller, Tout selectionner, Ajuster la vue, puis les modes de creation.
- Vue 3D : Modifier..., Supprimer, Centrer la vue ici, Selectionner dans le plan.

## Clavier
- Fleches : deplacer la selection de 1 cm (Maj : 10 cm). Supprimer et Retour arriere : supprimer. Cmd-A, Cmd-C, Cmd-X, Cmd-V, Cmd-D, Cmd-G, Maj-Cmd-G.
- Lettres des modes (V ou Echap selection, H main, W murs, R pieces, D cotes, T textes) sans modificateur, ignorees quand un champ texte a le focus.
- Cmd + / Cmd - / Cmd 0 : zoom avant, arriere, ajuster.

## Raccourcis standard du Mac
- Cmd-N nouveau plan vide, Cmd-O ouvrir, Ouvrir recent, Cmd-S enregistrer (si jamais enregistre : panneau Enregistrer sous), Maj-Cmd-S enregistrer sous, Cmd-W fermer la fenetre, Maj-Cmd-W fermer le document (propose d'enregistrer), Cmd-Q (propose d'enregistrer chaque document modifie), Cmd-Z / Maj-Cmd-Z, Cmd-virgule Reglages, Cmd-1..4 fenetres.
- Point dans le bouton rouge de fermeture quand le document est modifie (NSWindow.isDocumentEdited) et icone de fichier dans le titre (representedURL).

## Gestes
- Trackpad plan 2D : deux doigts = deplacer (reglage : zoomer), pincer = zoom sous le curseur, rotation deux doigts = pivoter la selection, double-tap deux doigts = ajuster / 100 %.
- Trackpad vue 3D : deux doigts dans n'importe quel sens = zoom vers le point sous le curseur (reglage : tourner), glisser (y compris le glisser a trois doigts du Mac) = tourner, Maj + glisser ou clic droit glisse = decaler, pincer = zoom vers le curseur.
- Souris : molette = zoom vers le curseur en 3D ; en 2D defiler (Cmd + molette = zoom, reglage pour inverser) ; bouton du milieu = main.
- Chaque geste continu = un seul pas d'annulation.

## Retour visuel
- Infobulle sur chaque bouton de barre d'outils avec son raccourci.
- Valeurs en direct (longueur, angle, cotes) pendant tout deplacement ou trace.
- Les elements desactives des menus sont grises, jamais caches.
