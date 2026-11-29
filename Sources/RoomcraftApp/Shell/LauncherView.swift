#if os(macOS)
import AppKit
import SwiftUI

/// Welcome / launcher window ("launcher").
struct LauncherView: View {
    @ObservedObject private var coordinator = AppCoordinator.shared
    @ObservedObject private var mcpController = MCPServerController.shared
    @Environment(\.openWindow) private var openWindow
    @State private var copiedRecently = false

    var body: some View {
        Group {
            if SnapshotRunner.isEnabled {
                Color.clear
                    .frame(width: 1, height: 1)
                    .background(LauncherWindowHider())
                    .onAppear {
                        AppCoordinator.shared.registerOpenWindow { kind, target in
                            openWindow(id: kind.rawValue, value: target)
                        }
                        SnapshotRunner.shared.startIfNeeded()
                    }
            } else {
                normalContent
                    .onAppear {
                        AppCoordinator.shared.registerOpenWindow { kind, target in
                            openWindow(id: kind.rawValue, value: target)
                        }
                    }
            }
        }
    }

    private var normalContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Roomcraft")
                        .font(.largeTitle.weight(.semibold))
                    Text("Plans 2D, vue 3D et édition de meubles Sweet Home 3D")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 10) {
                    Button("Nouveau plan") {
                        coordinator.newPlan()
                    }
                    .controlSize(.large)

                    Button("Ouvrir un plan...") {
                        coordinator.openFileWithPanel()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Plans récents")
                    .font(.headline)

                if coordinator.recentURLs.isEmpty {
                    Text("Aucun plan récent")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else {
                    List(coordinator.recentURLs, id: \.path) { url in
                        Button {
                            coordinator.openPlanSafely(url: url)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(url.deletingPathExtension().lastPathComponent)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Text((url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.inset)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            HStack(spacing: 10) {
                if let endpoint = mcpController.endpointURL, mcpController.isRunning {
                    Text("MCP : \(endpoint)")
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                    Spacer()
                    Button(copiedRecently ? "Copié" : "Copier") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(endpoint, forType: .string)
                        copiedRecently = true
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.5))
                            copiedRecently = false
                        }
                    }
                } else if let error = mcpController.errorMessage {
                    Text("MCP : \(error)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                } else {
                    Text("MCP : arrêté")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }
        .padding(24)
        .frame(minWidth: 520, minHeight: 380)
        .alert("Erreur", isPresented: Binding(
            get: { coordinator.alertError != nil },
            set: { if !$0 { coordinator.alertError = nil } }
        )) {
            Button("OK", role: .cancel) {
                coordinator.alertError = nil
            }
        } message: {
            Text(coordinator.alertError ?? "")
        }
    }
}

/// Immediately hides the launcher NSWindow in `--snapshot` mode so no welcome window is shown.
private struct LauncherWindowHider: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        HiderView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class HiderView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            SnapshotRunner.shared.registerLauncherWindow(window)
            window.alphaValue = 0
            window.orderOut(nil)
        }
    }
}
#endif
