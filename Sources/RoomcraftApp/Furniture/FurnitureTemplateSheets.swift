#if os(macOS)
import SwiftUI
import RoomcraftCore

struct CabinetTemplateSheet: View {
    @Environment(\.dismiss) private var dismiss

    let initialName: String
    let useMillimeters: Bool
    let onApply: (FurnitureRecipe) -> Void

    @State private var name: String = "Armoire"
    @State private var widthText: String = ""
    @State private var heightText: String = ""
    @State private var depthText: String = ""
    @State private var thicknessText: String = ""
    @State private var shelves: Int = 2
    @State private var doors: Int = 2
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Modèle : Armoire")
                .font(.headline)

            Form {
                TextField("Nom", text: $name)

                TextField("Largeur (\(unitLabel))", text: $widthText)
                TextField("Hauteur (\(unitLabel))", text: $heightText)
                TextField("Profondeur (\(unitLabel))", text: $depthText)
                TextField("Épaisseur (\(unitLabel))", text: $thicknessText)

                Stepper("Étagères : \(shelves)", value: $shelves, in: 0...12)
                Stepper("Portes : \(doors)", value: $doors, in: 0...4)
            }
            .formStyle(.grouped)

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Annuler") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Créer") {
                    createCabinet()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 380)
        .onAppear {
            if !initialName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && initialName != "Nouveau meuble" {
                name = initialName
            }
            widthText = FurnitureNumberFormat.formatCm(80, inMillimeters: useMillimeters)
            heightText = FurnitureNumberFormat.formatCm(200, inMillimeters: useMillimeters)
            depthText = FurnitureNumberFormat.formatCm(40, inMillimeters: useMillimeters)
            thicknessText = FurnitureNumberFormat.formatCm(1.8, inMillimeters: useMillimeters)
        }
    }

    private var unitLabel: String {
        useMillimeters ? "mm" : "cm"
    }

    private func createCabinet() {
        errorMessage = nil
        guard let width = FurnitureNumberFormat.parseCm(widthText, inMillimeters: useMillimeters), width > 0,
              let height = FurnitureNumberFormat.parseCm(heightText, inMillimeters: useMillimeters), height > 0,
              let depth = FurnitureNumberFormat.parseCm(depthText, inMillimeters: useMillimeters), depth > 0,
              let thickness = FurnitureNumberFormat.parseCm(thicknessText, inMillimeters: useMillimeters), thickness > 0 else {
            errorMessage = "Toutes les dimensions doivent être supérieures à 0."
            return
        }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? "Armoire" : trimmedName

        do {
            let recipe = try FurnitureTemplates.cabinet(
                name: finalName,
                width: width,
                height: height,
                depth: depth,
                thickness: thickness,
                shelves: shelves,
                doors: doors,
                body: PartMaterial(color: "#D4A373", roughness: 0.65, metalness: 0.0),
                facade: PartMaterial(color: "#E9D8A6", roughness: 0.55, metalness: 0.0),
                handle: PartMaterial(color: "#4A4E69", roughness: 0.3, metalness: 0.85)
            )
            onApply(recipe)
            dismiss()
        } catch {
            errorMessage = FurnitureLocalization.message(for: error)
        }
    }
}

struct TableTemplateSheet: View {
    @Environment(\.dismiss) private var dismiss

    let initialName: String
    let useMillimeters: Bool
    let onApply: (FurnitureRecipe) -> Void

    @State private var name: String = "Table"
    @State private var widthText: String = ""
    @State private var heightText: String = ""
    @State private var depthText: String = ""
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Modèle : Table")
                .font(.headline)

            Form {
                TextField("Nom", text: $name)
                TextField("Largeur (\(unitLabel))", text: $widthText)
                TextField("Hauteur (\(unitLabel))", text: $heightText)
                TextField("Profondeur (\(unitLabel))", text: $depthText)
            }
            .formStyle(.grouped)

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Annuler") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Créer") {
                    createTable()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 360)
        .onAppear {
            if !initialName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && initialName != "Nouveau meuble" {
                name = initialName
            }
            widthText = FurnitureNumberFormat.formatCm(120, inMillimeters: useMillimeters)
            heightText = FurnitureNumberFormat.formatCm(75, inMillimeters: useMillimeters)
            depthText = FurnitureNumberFormat.formatCm(80, inMillimeters: useMillimeters)
        }
    }

    private var unitLabel: String {
        useMillimeters ? "mm" : "cm"
    }

    private func createTable() {
        errorMessage = nil
        guard let width = FurnitureNumberFormat.parseCm(widthText, inMillimeters: useMillimeters), width > 0,
              let height = FurnitureNumberFormat.parseCm(heightText, inMillimeters: useMillimeters), height > 0,
              let depth = FurnitureNumberFormat.parseCm(depthText, inMillimeters: useMillimeters), depth > 0 else {
            errorMessage = "Toutes les dimensions doivent être supérieures à 0."
            return
        }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? "Table" : trimmedName

        do {
            let recipe = try FurnitureTemplates.table(
                name: finalName,
                width: width,
                height: height,
                depth: depth,
                top: PartMaterial(color: "#C69C6D", roughness: 0.6, metalness: 0.0),
                legs: PartMaterial(color: "#3A3A3C", roughness: 0.35, metalness: 0.75)
            )
            onApply(recipe)
            dismiss()
        } catch {
            errorMessage = FurnitureLocalization.message(for: error)
        }
    }
}
#endif
