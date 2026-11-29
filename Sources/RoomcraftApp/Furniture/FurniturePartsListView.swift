#if os(macOS)
import SwiftUI
import RoomcraftCore

struct FurniturePartsListView: View {
    @ObservedObject var model: FurnitureEditorModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Pièces")
                    .font(.headline)
                Spacer()
                Text("\(model.recipe.parts.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            if model.recipe.parts.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Text("Aucune pièce")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Ajoutez une planche, un cylindre ou utilisez un modèle.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                    Spacer()
                }
            } else {
                List(model.recipe.parts, id: \.id, selection: $model.selectedPartId) { part in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(part.name.isEmpty ? part.id : part.name)
                            .font(.body)
                            .lineLimit(1)
                        Text(FurniturePartRole.displayLabel(for: part.role))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                    .tag(part.id)
                }
                .listStyle(.sidebar)
            }

            Divider()

            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Button("+ Planche") {
                        model.addBoard()
                    }
                    .frame(maxWidth: .infinity)

                    Button("+ Cylindre") {
                        model.addCylinder()
                    }
                    .frame(maxWidth: .infinity)
                }

                HStack(spacing: 6) {
                    Button("Dupliquer") {
                        model.duplicateSelected()
                    }
                    .disabled(model.selectedPart == nil)
                    .frame(maxWidth: .infinity)

                    Button("Supprimer", role: .destructive) {
                        model.deleteSelected()
                    }
                    .disabled(model.selectedPart == nil)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(10)
        }
        .frame(width: 240)
        .background(Color(nsColor: .controlBackgroundColor))
    }
}
#endif
