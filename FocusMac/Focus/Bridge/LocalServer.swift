import Foundation
import Network
import Observation

nonisolated struct BridgeStatus: Codable, Equatable, Sendable {
    /// Focusing (running or paused): YouTube study mode applies.
    var inSession: Bool
    /// Focusing and not paused: distraction warnings apply.
    var active: Bool
    var remainingSeconds: Int?
    var subject: String?
    var distractingSites: [String]
    var continuedTargets: [String]
    var strictness: DistractionStrictness = .gentle
    var waitSeconds: Int = 0
    var canUsePurposePass: Bool = true
    var continuePassMinutes: Int? = nil
}

nonisolated struct BridgeSlip: Codable, Equatable, Sendable {
    var kind: SlipKind
    var target: String
    var continued: Bool
    /// The user said they need this site for study: not a slip.
    var purpose: Bool?
}

nonisolated struct HTTPRequest: Equatable, Sendable {
    var method: String
    var path: String
    var headers: [String: String]
    var body: Data

    /// Parses a complete request; returns nil while more bytes are needed or if malformed.
    static func parse(_ data: Data) -> HTTPRequest? {
        let separator = Data("\r\n\r\n".utf8)
        guard let headerEnd = data.range(of: separator),
              let head = String(data: data[..<headerEnd.lowerBound], encoding: .utf8) else { return nil }
        let lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.first?.split(separator: " ") ?? []
        guard requestLine.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let length = Int(headers["content-length"] ?? "0") ?? 0
        let body = data[headerEnd.upperBound...]
        guard body.count >= length else { return nil }
        return HTTPRequest(method: String(requestLine[0]), path: String(requestLine[1]),
                           headers: headers, body: Data(body.prefix(length)))
    }

    /// A request from the browser, as opposed to a web page or a wrong Host. Web pages send an http(s)
    /// Origin and are refused; a wrong Host blocks DNS rebinding. The token (`Bridge`) does the rest.
    var isAllowed: Bool {
        if let host = headers["host"], !["127.0.0.1:\(LocalServer.port)", "localhost:\(LocalServer.port)"].contains(host) {
            return false
        }
        guard let origin = headers["origin"] else { return true }
        return ["chrome-extension://", "extension://", "moz-extension://", "safari-web-extension://"]
            .contains { origin.hasPrefix($0) }
    }
}

/// What the bridge answers: the status code, the body, and whether the extension asked.
nonisolated struct BridgeAnswer: Equatable, Sendable {
    var status: Int
    var body: Data
    /// Updates "Extension: Connected" in Settings.
    var isContact: Bool
}

/// The bridge's rules, apart from the network, so they can be tested.
nonisolated enum Bridge {
    /// Only the Focus extension gets through: it alone has the token the app writes into its installed
    /// copy. Another extension, a web page that guesses it, or a tool without it gets nothing.
    static func answer(to request: HTTPRequest, token: String, status: () -> BridgeStatus,
                       record: (BridgeSlip) -> Void) -> BridgeAnswer {
        guard !token.isEmpty, request.headers["x-focus-token"] == token, request.isAllowed else {
            return BridgeAnswer(status: 403, body: Data(), isContact: false)
        }
        switch (request.method, request.path) {
        case ("GET", "/status"):
            return BridgeAnswer(status: 200, body: (try? JSONEncoder().encode(status())) ?? Data("{}".utf8), isContact: true)
        case ("POST", "/slip"):
            guard let slip = try? JSONDecoder().decode(BridgeSlip.self, from: request.body),
                  slip.kind != .app, slip.target.count <= 253 else {
                return BridgeAnswer(status: 400, body: Data(), isContact: true)
            }
            record(slip)
            return BridgeAnswer(status: 204, body: Data(), isContact: true)
        default:
            return BridgeAnswer(status: 404, body: Data(), isContact: true)
        }
    }
}

/// A tiny HTTP server on 127.0.0.1 for the browser extension. Never reachable from the network.
@Observable
final class LocalServer {
    nonisolated static let port: UInt16 = 47823
    private static let maxRequestSize = 64 * 1024

    private(set) var lastContact: Date?
    private(set) var errorMessage: String?

    @ObservationIgnored var statusProvider: () -> BridgeStatus = {
        BridgeStatus(inSession: false, active: false, distractingSites: [], continuedTargets: [])
    }
    @ObservationIgnored var slipHandler: (BridgeSlip) -> Void = { _ in }
    /// The token every request must carry; the one the installed extension was given.
    @ObservationIgnored var expectedToken: () -> String = { "" }
    @ObservationIgnored private var listener: NWListener?

    func isExtensionConnected(at now: Date = .now) -> Bool {
        guard let lastContact else { return false }
        return now.timeIntervalSince(lastContact) < 20
    }

    func start() {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(integerLiteral: Self.port))
        parameters.allowLocalEndpointReuse = true
        do {
            let listener = try NWListener(using: parameters)
            listener.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated { self?.accept(connection) }
            }
            listener.stateUpdateHandler = { [weak self] state in
                MainActor.assumeIsolated {
                    switch state {
                    case .failed(let error):
                        self?.errorMessage = "The browser bridge couldn't start (\(error.localizedDescription))."
                        Log.bridge.error("Listener failed: \(error.localizedDescription, privacy: .public)")
                    case .ready:
                        self?.errorMessage = nil
                    default:
                        break
                    }
                }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            errorMessage = "The browser bridge couldn't start (\(error.localizedDescription))."
        }
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: .main)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: Self.maxRequestSize) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self else { connection.cancel(); return }
                var buffer = buffer
                if let data { buffer.append(data) }
                if let request = HTTPRequest.parse(buffer) {
                    self.respond(to: request, on: connection)
                } else if isComplete || error != nil || buffer.count > Self.maxRequestSize {
                    connection.cancel()
                } else {
                    self.receive(on: connection, buffer: buffer)
                }
            }
        }
    }

    private func respond(to request: HTTPRequest, on connection: NWConnection) {
        let answer = Bridge.answer(to: request, token: expectedToken(), status: statusProvider, record: slipHandler)
        if answer.isContact { lastContact = .now }
        send(answer.status, answer.body, on: connection)
    }

    private func send(_ status: Int, _ body: Data, on connection: NWConnection) {
        let reason = [200: "OK", 204: "No Content", 400: "Bad Request", 403: "Forbidden", 404: "Not Found"][status] ?? "OK"
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        head += "Content-Type: application/json\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Cache-Control: no-store\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}
