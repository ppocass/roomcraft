#if os(macOS)
import AppKit
import SwiftUI
import RoomcraftCore

/// Background image drawn under the plan, in plan coordinates (cm).
struct PlanBackgroundDrawing {
    let image: NSImage
    let worldRect: CGRect
}

/// Picture chosen by the user, waiting for its scale.
struct PendingBackgroundImage: Identifiable {
    let id = UUID()
    let data: Data
    let fileName: String
    let image: NSImage

    var pixelSize: CGSize {
        let rep = image.representations.first
        return CGSize(width: rep?.pixelsWide ?? Int(image.size.width), height: rep?.pixelsHigh ?? Int(image.size.height))
    }
}

/// Scale of a background image, like the Sweet Home 3D wizard: two points of known distance, then the point that
/// becomes the plan origin (optional, top-left corner by default).
struct BackgroundImageSheet: View {
    let pending: PendingBackgroundImage
    /// nil = cancelled.
    var onDone: (PlanBackgroundImage?) -> Void

    enum Step: String, CaseIterable, Identifiable {
        case scale = "Mesure", origin = "Origine"
        var id: String { rawValue }
    }

    @State private var step: Step = .scale
    @State private var start: CGPoint?
    @State private var end: CGPoint?
    @State private var origin: CGPoint?
    @State private var lengthText = ""
    @ObservedObject private var prefs = AppPreferences.shared

    private let area = CGSize(width: 640, height: 440)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Image de fond").font(.title2.weight(.semibold))
            Picker("", selection: $step) {
                ForEach(Step.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 240)
            Text(step == .scale
                 ? "Clique sur les deux bouts d'une longueur que tu connais (un mur coté, une pièce), puis tape sa vraie longueur."
                 : "Clique sur le point de l'image qui sera l'origine du plan (facultatif, coin haut gauche sinon).")
                .font(.callout)
                .foregroundStyle(.secondary)

            imageArea

            HStack(spacing: 8) {
                Text("Longueur réelle")
                TextField("ex. 350", text: $lengthText)
                    .frame(width: 90)
                    .textFieldStyle(.roundedBorder)
                Text("cm").foregroundStyle(.secondary)
                if let px = pixelLength {
                    Text("· \(Int(px.rounded())) pixels").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Annuler") { onDone(nil) }
                    .keyboardShortcut(.cancelAction)
                Button("Valider") { onDone(spec) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(spec == nil)
            }
        }
        .padding(20)
    }

    // MARK: - Image with the clicked points

    private var displayScale: CGFloat {
        let px = pending.pixelSize
        guard px.width > 0, px.height > 0 else { return 1 }
        return min(area.width / px.width, area.height / px.height)
    }

    private var imageArea: some View {
        let s = displayScale
        let size = CGSize(width: pending.pixelSize.width * s, height: pending.pixelSize.height * s)
        return ZStack(alignment: .topLeading) {
            Image(nsImage: pending.image)
                .resizable()
                .interpolation(.high)
                .frame(width: size.width, height: size.height)
            Canvas { context, _ in
                if let start {
                    let a = CGPoint(x: start.x * s, y: start.y * s)
                    if let end {
                        let b = CGPoint(x: end.x * s, y: end.y * s)
                        var line = Path()
                        line.move(to: a)
                        line.addLine(to: b)
                        context.stroke(line, with: .color(.red), lineWidth: 2)
                        mark(b, .red, in: &context)
                    }
                    mark(a, .red, in: &context)
                }
                if let origin {
                    let o = CGPoint(x: origin.x * s, y: origin.y * s)
                    var cross = Path()
                    cross.move(to: CGPoint(x: o.x - 9, y: o.y))
                    cross.addLine(to: CGPoint(x: o.x + 9, y: o.y))
                    cross.move(to: CGPoint(x: o.x, y: o.y - 9))
                    cross.addLine(to: CGPoint(x: o.x, y: o.y + 9))
                    context.stroke(cross, with: .color(.green), lineWidth: 2)
                }
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { value in
                let p = CGPoint(x: value.location.x / s, y: value.location.y / s)
                click(p)
            })
        }
        .frame(width: area.width, height: area.height, alignment: .center)
        .background(Color(nsColor: .underPageBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private func mark(_ p: CGPoint, _ color: Color, in context: inout GraphicsContext) {
        context.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)), with: .color(color))
    }

    private func click(_ p: CGPoint) {
        switch step {
        case .scale:
            if start == nil || end != nil {
                start = p
                end = nil
            } else {
                end = p
            }
        case .origin:
            origin = p
        }
    }

    // MARK: - Result

    private var pixelLength: Double? {
        guard let start, let end else { return nil }
        return hypot(end.x - start.x, end.y - start.y)
    }

    private var lengthValue: Double? {
        let v = Double(lengthText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
        return (v ?? 0) > 0 ? v : nil
    }

    private var spec: PlanBackgroundImage? {
        guard let start, let end, let length = lengthValue, let px = pixelLength, px > 0 else { return nil }
        let cmPerPixel = length / px
        return PlanBackgroundImage(
            image: "",
            scaleDistance: length,
            start: PlanPoint(x: start.x, y: start.y),
            end: PlanPoint(x: end.x, y: end.y),
            xOrigin: Double(origin?.x ?? 0) * cmPerPixel,
            yOrigin: Double(origin?.y ?? 0) * cmPerPixel
        )
    }
}
#endif
