#if os(macOS)
import SwiftUI

/// Reference window listing keyboard shortcuts, Mac standard shortcuts, trackpad/mouse gestures, and walk controls.
struct ShortcutsView: View {
    private struct ShortcutRow: Identifiable {
        let id = UUID()
        let keys: String
        let description: String
    }

    private struct ShortcutSection: Identifiable {
        let id = UUID()
        let title: String
        let rows: [ShortcutRow]
    }

    private static let sections: [ShortcutSection] = [
        ShortcutSection(
            title: "Clavier",
            rows: [
                ShortcutRow(keys: "Flèches", description: "Déplacer la sélection de 1 cm (Maj : 10 cm)"),
                ShortcutRow(keys: "Supprimer / Retour arrière", description: "Supprimer la sélection"),
                ShortcutRow(keys: "Cmd-A", description: "Tout sélectionner"),
                ShortcutRow(keys: "Cmd-C / Cmd-X / Cmd-V", description: "Copier / Couper / Coller"),
                ShortcutRow(keys: "Cmd-D", description: "Dupliquer"),
                ShortcutRow(keys: "Cmd-G / Maj-Cmd-G", description: "Grouper / Dissocier"),
                ShortcutRow(keys: "Cmd-E", description: "Modifier la sélection"),
                ShortcutRow(
                    keys: "V ou Échap / H / W / R / D / T",
                    description: "Modes du plan : Sélection, Main, Murs, Pièces, Cotes, Textes (sans modificateur, ignorés lorsqu'un champ texte a le focus)"
                ),
                ShortcutRow(keys: "Cmd-+ / Cmd-- / Cmd-0", description: "Zoom avant, zoom arrière, ajuster à la fenêtre"),
            ]
        ),
        ShortcutSection(
            title: "Raccourcis standard du Mac",
            rows: [
                ShortcutRow(keys: "Cmd-N", description: "Nouveau plan vide"),
                ShortcutRow(keys: "Cmd-O", description: "Ouvrir un plan (et Ouvrir récent)"),
                ShortcutRow(keys: "Cmd-S", description: "Enregistrer (si jamais enregistré : panneau Enregistrer sous)"),
                ShortcutRow(keys: "Maj-Cmd-S", description: "Enregistrer sous..."),
                ShortcutRow(keys: "Cmd-W", description: "Fermer la fenêtre"),
                ShortcutRow(keys: "Maj-Cmd-W", description: "Fermer le document (propose d'enregistrer)"),
                ShortcutRow(keys: "Cmd-Q", description: "Quitter (propose d'enregistrer chaque document modifié)"),
                ShortcutRow(keys: "Cmd-Z / Maj-Cmd-Z", description: "Annuler / Rétablir"),
                ShortcutRow(keys: "Cmd-,", description: "Réglages"),
                ShortcutRow(keys: "Cmd-1 / Cmd-2 / Cmd-3 / Cmd-4", description: "Fenêtres : Plan 2D, Vue 3D, Promenade, Nouveau meuble"),
                ShortcutRow(keys: "Maj-Cmd-?", description: "Raccourcis clavier et gestes"),
                ShortcutRow(
                    keys: "Bouton rouge et titre",
                    description: "Point dans le bouton rouge de fermeture quand le document est modifié et icône de fichier dans le titre"
                ),
            ]
        ),
        ShortcutSection(
            title: "Gestes",
            rows: [
                ShortcutRow(
                    keys: "Trackpad plan 2D",
                    description: "Deux doigts = déplacer (réglage : zoomer), pincer = zoom sous le curseur, rotation deux doigts = pivoter la sélection, double-tap deux doigts = ajuster / 100 %"
                ),
                ShortcutRow(
                    keys: "Trackpad vue 3D",
                    description: "Deux doigts dans n'importe quel sens = zoom vers le point sous le curseur (réglage : tourner), glisser (y compris le glisser à trois doigts du Mac) = tourner, Maj + glisser ou clic droit glissé = décaler, pincer = zoom vers le curseur"
                ),
                ShortcutRow(
                    keys: "Souris",
                    description: "Molette = zoom vers le curseur en 3D ; en 2D défiler (Cmd + molette = zoom, réglage pour inverser) ; bouton du milieu = main"
                ),
                ShortcutRow(keys: "Annulation", description: "Chaque geste continu = un seul pas d'annulation"),
            ]
        ),
        ShortcutSection(
            title: "Promenade",
            rows: [
                ShortcutRow(
                    keys: "ZQSD",
                    description: "Se déplacer · Z Z ou Maj : sprinter · Espace Espace : voler / arrêter de voler · Espace / Ctrl en vol : monter / descendre · E : interagir · Échap : libérer la souris"
                ),
            ]
        ),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ForEach(Self.sections) { section in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(section.title)
                            .font(.headline)

                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(section.rows) { row in
                                HStack(alignment: .top, spacing: 12) {
                                    Text(row.keys)
                                        .font(.system(.callout, design: .monospaced).weight(.medium))
                                        .frame(width: 210, alignment: .leading)
                                        .foregroundStyle(.primary)

                                    Text(row.description)
                                        .font(.callout)
                                        .foregroundStyle(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(.vertical, 3)
                            }
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(.quaternary.opacity(0.4))
                        )
                    }
                }
            }
            .padding(20)
        }
        .frame(minWidth: 560, minHeight: 460)
    }
}
#endif
