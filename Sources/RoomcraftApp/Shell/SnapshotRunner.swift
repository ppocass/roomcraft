#if os(macOS)
import AppKit
import Darwin
import Foundation

/// Handles `--open <file> --snapshot <plan|orbit|walk|furniture> --snapshot-out <png> [--snapshot-delay 4] [--snapshot-size 1400x900]`.
@MainActor
final class SnapshotRunner {
    static let shared = SnapshotRunner()

    nonisolated static var isEnabled: Bool {
        let args = CommandLine.arguments
        return args.contains("--snapshot") || args.contains("--snapshot-out")
    }

    struct Config {
        let openPath: String
        let kind: RoomcraftWindowKind
        let outPath: String
        let delay: Double
        let size: NSSize
    }

    private var watchdogArmed = false
    private var started = false
    private weak var launcherWindow: NSWindow?

    private init() {}

    func registerLauncherWindow(_ window: NSWindow) {
        launcherWindow = window
    }

    /// Arms a hard 45-second watchdog exiting with code 2 no matter what happens.
    func armWatchdogIfNeeded() {
        guard Self.isEnabled, !watchdogArmed else { return }
        watchdogArmed = true
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 45.0) {
            Self.writeStderr("Erreur : dépassement du délai de 45 s en mode capture.\n")
            Darwin.exit(2)
        }
    }

    func startIfNeeded() {
        guard Self.isEnabled, !started else { return }
        started = true
        armWatchdogIfNeeded()

        let config: Config
        switch Self.parseArguments() {
        case .success(let parsed):
            config = parsed
        case .failure(let message):
            Self.fail(message)
        }

        Task { @MainActor in
            await self.run(config: config)
        }
    }

    private func run(config: Config) async {
        let inputURL = URL(fileURLWithPath: config.openPath)
        let store: HomeStore
        do {
            store = try await StoreRegistry.shared.open(url: inputURL)
        } catch {
            Self.fail("Impossible d'ouvrir « \(config.openPath) » : \(error.localizedDescription)")
        }

        AppCoordinator.shared.openWindow(
            kind: config.kind,
            target: WindowTarget(storeId: store.id)
        )

        let window = await AppCoordinator.shared.waitForWindow(storeId: store.id, kind: config.kind)

        if let launcher = launcherWindow, launcher !== window {
            launcher.orderOut(nil)
            launcher.close()
            launcherWindow = nil
        }

        window.setContentSize(config.size)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        if config.delay > 0 {
            try? await Task.sleep(for: .seconds(config.delay))
        }

        window.setContentSize(config.size)
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()

        do {
            let pngData = try capturePNG(store: store, kind: config.kind, window: window)
            let outURL = URL(fileURLWithPath: config.outPath)
            let parent = outURL.deletingLastPathComponent()
            if !parent.path.isEmpty {
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            }
            try pngData.write(to: outURL)
        } catch {
            Self.fail("Capture échouée : \(error.localizedDescription)")
        }

        fflush(stdout)
        fflush(stderr)
        Darwin.exit(0)
    }

    private func capturePNG(store: HomeStore, kind: RoomcraftWindowKind, window: NSWindow) throws -> Data {
        if let provider = store.snapshotProviders[kind] {
            guard let image = provider() else {
                throw SnapshotError.message("Le fournisseur d'aperçu pour \(kind.rawValue) a renvoyé nil.")
            }
            guard let tiff = image.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else {
                throw SnapshotError.message("Impossible d'encoder l'image PNG du fournisseur.")
            }
            return png
        }

        guard let contentView = window.contentView else {
            throw SnapshotError.message("La fenêtre ne possède pas de contentView.")
        }
        let bounds = contentView.bounds
        guard bounds.width > 0, bounds.height > 0,
              let rep = contentView.bitmapImageRepForCachingDisplay(in: bounds) else {
            throw SnapshotError.message("Impossible d'allouer le tampon de capture pour la fenêtre.")
        }
        contentView.cacheDisplay(in: bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw SnapshotError.message("Impossible d'encoder l'image PNG de la fenêtre.")
        }
        return png
    }

    // MARK: - Argument Parsing

    private enum ParseResult {
        case success(Config)
        case failure(String)
    }

    private enum SnapshotError: Error, LocalizedError {
        case message(String)
        var errorDescription: String? {
            switch self {
            case .message(let m): return m
            }
        }
    }

    private static func parseArguments() -> ParseResult {
        let args = CommandLine.arguments

        func value(after flag: String) -> String? {
            guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else {
                return nil
            }
            return args[idx + 1]
        }

        guard let openPath = value(after: "--open"), !openPath.isEmpty else {
            return .failure("Argument --open <fichier> manquant.")
        }
        guard let kindRaw = value(after: "--snapshot"),
              let kind = RoomcraftWindowKind(rawValue: kindRaw) else {
            return .failure("Argument --snapshot invalide (attendu : plan, orbit, walk ou furniture).")
        }
        guard let outPath = value(after: "--snapshot-out"), !outPath.isEmpty else {
            return .failure("Argument --snapshot-out <png> manquant.")
        }

        var delay = 4.0
        if let delayStr = value(after: "--snapshot-delay") {
            guard let parsed = Double(delayStr), parsed >= 0 else {
                return .failure("Argument --snapshot-delay invalide : \(delayStr)")
            }
            delay = parsed
        }

        var size = NSSize(width: 1400, height: 900)
        if let sizeStr = value(after: "--snapshot-size") {
            let parts = sizeStr.lowercased().split(separator: "x", omittingEmptySubsequences: false)
            guard parts.count == 2,
                  let w = Double(parts[0]), w > 0,
                  let h = Double(parts[1]), h > 0 else {
                return .failure("Argument --snapshot-size invalide (attendu WxH) : \(sizeStr)")
            }
            size = NSSize(width: w, height: h)
        }

        return .success(Config(openPath: openPath, kind: kind, outPath: outPath, delay: delay, size: size))
    }

    nonisolated private static func writeStderr(_ text: String) {
        FileHandle.standardError.write(Data(text.utf8))
    }

    nonisolated private static func fail(_ message: String) -> Never {
        writeStderr("Erreur : \(message)\n")
        Darwin.exit(1)
    }
}
#endif
