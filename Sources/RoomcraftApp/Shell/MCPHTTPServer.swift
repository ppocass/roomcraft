#if os(macOS)
import Combine
import Foundation
import Network
import RoomcraftCore

/// Local HTTP/1.1 MCP server bound to 127.0.0.1 (ports 47820...47829, or --mcp-port N; 47800/47801 belong to FigCraft/PhotoCraft).
/// Exposes SceneTools for the active document plus `open_plan`.
@MainActor
final class MCPServerController: ObservableObject {
    static let shared = MCPServerController()

    private static let defaultPorts: [UInt16] = Array(47820...47829)
    private static let enabledDefaultsKey = "mcpEnabled"

    @Published private(set) var boundPort: UInt16?
    @Published private(set) var isRunning = false
    @Published private(set) var errorMessage: String?

    var endpointURL: String? {
        boundPort.map { "http://127.0.0.1:\($0)/mcp" }
    }

    private let server: MCPServer
    private let networkQueue = DispatchQueue(label: "com.ppocass.roomcraft.mcp-http")
    private var listenerBox: ListenerBox?
    private var cancellables: Set<AnyCancellable> = []
    private var currentActiveStoreId: UUID?
    private var hasSyncedToolsOnce = false
    private var toolSyncTask: Task<Void, Never>?
    private var started = false

    private init() {
        self.server = MCPServer(name: "roomcraft", version: "0.1.0", tools: [Self.makeOpenPlanTool()])
        self.hasSyncedToolsOnce = true
        self.currentActiveStoreId = nil
        observeActiveStore()
    }

    func startIfConfigured() {
        guard !started else { return }
        started = true

        let overridePort = Self.parseMCPPortArgument()
        let isEnabled: Bool
        if overridePort != nil {
            isEnabled = true
        } else if UserDefaults.standard.object(forKey: Self.enabledDefaultsKey) == nil {
            isEnabled = true
        } else {
            isEnabled = UserDefaults.standard.bool(forKey: Self.enabledDefaultsKey)
        }

        guard isEnabled else {
            isRunning = false
            boundPort = nil
            errorMessage = nil
            return
        }

        let portsToTry = overridePort.map { [$0] } ?? Self.defaultPorts
        Task { [weak self] in
            await self?.startListening(ports: portsToTry)
        }
    }

    func stop() {
        listenerBox?.cancel()
        listenerBox = nil
        isRunning = false
        boundPort = nil
    }

    // MARK: - Tool Synchronization

    private func observeActiveStore() {
        let registry = StoreRegistry.shared
        Publishers.CombineLatest(registry.$activeStoreId, registry.$stores)
            .sink { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    self?.syncToolsIfNeeded()
                }
            }
            .store(in: &cancellables)
    }

    private func syncToolsIfNeeded() {
        let activeStore = StoreRegistry.shared.activeStore
        let nextId = activeStore?.id
        if hasSyncedToolsOnce && nextId == currentActiveStoreId {
            return
        }
        hasSyncedToolsOnce = true
        currentActiveStoreId = nextId

        var tools: [MCPTool] = []
        if let store = activeStore {
            tools.append(contentsOf: SceneTools.tools(for: store.session))
        }
        tools.append(Self.makeOpenPlanTool())

        let server = self.server
        let previousTask = toolSyncTask
        toolSyncTask = Task {
            _ = await previousTask?.result
            await server.setTools(tools)
        }
    }

    private static func makeOpenPlanTool() -> MCPTool {
        MCPTool(
            name: "open_plan",
            description: "Ouvre un fichier .sh3d dans Roomcraft et affiche sa fenêtre Plan 2D.",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "path": .object([
                        "type": .string("string"),
                        "description": .string("Chemin du fichier .sh3d à ouvrir.")
                    ])
                ]),
                "required": .array([.string("path")])
            ]),
            handler: { args in
                guard let path = args["path"]?.stringValue, !path.isEmpty else {
                    throw OpenPlanToolError.missingPath
                }
                let result = try await AppCoordinator.shared.openPlanFromMCP(path: path)
                let payload: JSONValue = .object([
                    "opened": .string(result.path),
                    "walls": .number(Double(result.walls)),
                    "furniture": .number(Double(result.furniture))
                ])
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
                let data = try encoder.encode(payload)
                let text = String(data: data, encoding: .utf8) ?? "{}"
                return .text(text)
            }
        )
    }

    // MARK: - NWListener Startup & Framing

    private func startListening(ports: [UInt16]) async {
        for port in ports {
            do {
                let box = try await bindListener(port: port)
                self.listenerBox = box
                self.boundPort = port
                self.isRunning = true
                self.errorMessage = nil
                return
            } catch {
                continue
            }
        }
        self.isRunning = false
        self.boundPort = nil
        self.errorMessage = "Impossible d'ouvrir le port MCP (47820–47829)."
    }

    private func bindListener(port: UInt16) async throws -> ListenerBox {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw BindError.invalidPort
        }
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host("127.0.0.1"),
            port: nwPort
        )
        let listener = try NWListener(using: params)
        let box = ListenerBox(listener: listener, server: server, queue: networkQueue)
        try await box.start()
        return box
    }

    private static func parseMCPPortArgument() -> UInt16? {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "--mcp-port"), index + 1 < args.count else {
            return nil
        }
        return UInt16(args[index + 1])
    }

    private enum BindError: Error {
        case invalidPort
        case failed(String)
    }

    private enum OpenPlanToolError: Error, LocalizedError {
        case missingPath

        var errorDescription: String? {
            switch self {
            case .missingPath:
                return "Paramètre 'path' manquant."
            }
        }
    }

    /// Encapsulates NWListener/NWConnection callbacks on the serial network queue for Swift 6 Sendable safety.
    private final class ListenerBox: @unchecked Sendable {
        private let listener: NWListener
        private let server: MCPServer
        private let queue: DispatchQueue
        private var settled = false

        init(listener: NWListener, server: MCPServer, queue: DispatchQueue) {
            self.listener = listener
            self.server = server
            self.queue = queue
        }

        func start() async throws {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                listener.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        if !self.settled {
                            self.settled = true
                            self.installRuntimeHandlers()
                            continuation.resume()
                        }
                    case .waiting(let err):
                        if !self.settled {
                            self.settled = true
                            self.listener.stateUpdateHandler = nil
                            self.listener.cancel()
                            continuation.resume(throwing: BindError.failed(err.localizedDescription))
                        }
                    case .failed(let err):
                        if !self.settled {
                            self.settled = true
                            self.listener.stateUpdateHandler = nil
                            self.listener.cancel()
                            continuation.resume(throwing: BindError.failed(err.localizedDescription))
                        }
                    case .cancelled:
                        if !self.settled {
                            self.settled = true
                            continuation.resume(throwing: BindError.failed("Annulé"))
                        }
                    default:
                        break
                    }
                }
                listener.newConnectionHandler = { [weak self] connection in
                    self?.handleConnection(connection)
                }
                listener.start(queue: queue)
            }
        }

        private func installRuntimeHandlers() {
            listener.stateUpdateHandler = { state in
                if case .failed = state {
                    Task { @MainActor in
                        MCPServerController.shared.stop()
                    }
                }
            }
        }

        func cancel() {
            listener.stateUpdateHandler = nil
            listener.newConnectionHandler = nil
            listener.cancel()
        }

        private func handleConnection(_ connection: NWConnection) {
            let connBox = ConnectionBox(connection: connection, server: server, queue: queue)
            connBox.start()
        }
    }

    private final class ConnectionBox: @unchecked Sendable {
        private let connection: NWConnection
        private let server: MCPServer
        private let queue: DispatchQueue
        private var buffer = Data()

        init(connection: NWConnection, server: MCPServer, queue: DispatchQueue) {
            self.connection = connection
            self.server = server
            self.queue = queue
        }

        func start() {
            connection.start(queue: queue)
            receiveNext()
        }

        private func receiveNext() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [self] data, _, isComplete, error in
                if let data, !data.isEmpty {
                    buffer.append(data)
                }

                if MCPHTTP.isComplete(buffer) {
                    let requestData = buffer
                    Task {
                        let response = await MCPHTTP.respond(to: requestData, server: server)
                        self.connection.send(content: response, completion: .contentProcessed { _ in
                            self.connection.cancel()
                        })
                    }
                    return
                }

                if error != nil || isComplete {
                    if buffer.isEmpty {
                        self.connection.cancel()
                    } else {
                        let requestData = buffer
                        Task {
                            let response = await MCPHTTP.respond(to: requestData, server: server)
                            self.connection.send(content: response, completion: .contentProcessed { _ in
                                self.connection.cancel()
                            })
                        }
                    }
                    return
                }

                receiveNext()
            }
        }
    }
}
#endif
