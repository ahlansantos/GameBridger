import Foundation
import Darwin

/// Minimal Discord Rich Presence client.
///
/// Talks straight to Discord's local IPC socket (no SDK, no dependency) —
/// this is the same protocol discord-rpc / discord-sdk use under the hood.
/// Discord must be running locally; if it isn't, calls are silently no-ops
/// except for `onLog`, which reports what happened so it's not a black box.
///
/// IMPORTANT: `clientID` below must be a real Application ID from
/// https://discord.com/developers/applications (create an app there, free,
/// 2 minutes). Without a valid ID Discord rejects the handshake.
final class DiscordRPC {
    static let shared = DiscordRPC()

    private var socketFD: Int32 = -1
    private var connected = false
    private var ready = false
    private var idleStart: Date?
    private let clientID: String
    private let queue = DispatchQueue(label: "com.gamebridge.discordrpc")

    /// Wired up by ProcessRunner so connection failures show in the Logs tab
    /// instead of disappearing silently.
    var onLog: ((String) -> Void)?

    private init(clientID: String = "1537958321892495440") {
        self.clientID = clientID
    }

    func updatePresence(gameName: String) {
        queue.async { [weak self] in
            guard let self = self else { return }
            if !self.ready { self.connectSocket() }
            guard self.ready else {
                self.onLog?("[Discord] Not connected — is Discord Desktop open and logged in?")
                return
            }
            let payload: [String: Any] = [
                "cmd": "SET_ACTIVITY",
                "args": [
                    "pid": ProcessInfo.processInfo.processIdentifier,
                    "activity": [
                        "details": "Playing \(gameName)",
                        "state": "via GameBridge",
                        "timestamps": ["start": Int(Date().timeIntervalSince1970)],
                        "assets": [
                            "large_image": "gamebridge_icon",
                            "large_text": "GameBridge"
                        ]
                    ]
                ],
                "nonce": UUID().uuidString
            ]
            self.send(opcode: 1, payload: payload)
            self.onLog?("[Discord] Presence set: Playing \(gameName)")
        }
    }

    /// Shown while GameBridge is open but no game is running — e.g. browsing
    /// the menu, configuring a bottle, downloading a runner.
    func updateIdlePresence() {
        queue.async { [weak self] in
            guard let self = self else { return }
            if self.idleStart == nil { self.idleStart = Date() }
            if !self.ready { self.connectSocket() }
            guard self.ready else {
                self.onLog?("[Discord] Not connected — is Discord Desktop open and logged in?")
                return
            }
            let payload: [String: Any] = [
                "cmd": "SET_ACTIVITY",
                "args": [
                    "pid": ProcessInfo.processInfo.processIdentifier,
                    "activity": [
                        "details": "In the menu",
                        "state": "via GameBridge",
                        "timestamps": ["start": Int((self.idleStart ?? Date()).timeIntervalSince1970)],
                        "assets": [
                            "large_image": "gamebridge_icon",
                            "large_text": "GameBridge"
                        ]
                    ]
                ],
                "nonce": UUID().uuidString
            ]
            self.send(opcode: 1, payload: payload)
            self.onLog?("[Discord] Presence set: idle in menu")
        }
    }

    func clearPresence() {
        idleStart = nil
        queue.async { [weak self] in
            guard let self = self, self.ready else { return }
            let payload: [String: Any] = [
                "cmd": "SET_ACTIVITY",
                "args": ["pid": ProcessInfo.processInfo.processIdentifier],
                "nonce": UUID().uuidString
            ]
            self.send(opcode: 1, payload: payload)
        }
    }

    func disconnect() {
        idleStart = nil
        queue.async { [weak self] in
            guard let self = self, self.connected else { return }
            close(self.socketFD)
            self.socketFD = -1
            self.connected = false
            self.ready = false
        }
    }

    // MARK: - Low-level IPC (Discord's local unix-socket protocol)

    private func connectSocket() {
        let base = ProcessInfo.processInfo.environment["TMPDIR"] ?? "/tmp"
        let root = base.hasSuffix("/") ? String(base.dropLast()) : base

        for i in 0..<10 {
            let path = "\(root)/discord-ipc-\(i)"
            guard FileManager.default.fileExists(atPath: path) else { continue }

            let fd = socket(AF_UNIX, SOCK_STREAM, 0)
            guard fd >= 0 else { continue }

            var timeout = timeval(tv_sec: 2, tv_usec: 0)
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

            var addr = sockaddr_un()
            addr.sun_family = sa_family_t(AF_UNIX)
            // macOS's sockaddr_un has a leading length byte — leaving it at 0
            // is a classic silent-failure cause for AF_UNIX connect() here.
            addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)

            let pathBytes = Array(path.utf8)
            let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
            guard pathBytes.count < maxLen else { close(fd); continue }

            withUnsafeMutableBytes(of: &addr.sun_path) { raw in
                let charPtr = raw.bindMemory(to: CChar.self)
                for (idx, byte) in pathBytes.enumerated() {
                    charPtr[idx] = CChar(bitPattern: byte)
                }
                charPtr[pathBytes.count] = 0
            }

            let size = socklen_t(MemoryLayout<sockaddr_un>.size)
            let result: Int32 = withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.connect(fd, sockPtr, size)
                }
            }

            guard result == 0 else { close(fd); continue }

            socketFD = fd
            connected = true

            if handshakeAndWaitForAck() {
                ready = true
                onLog?("[Discord] Connected to Discord IPC (socket \(i)).")
                return
            }

            onLog?("[Discord] Handshake with socket \(i) didn't get an answer, trying next…")
            close(fd)
            connected = false
        }

        connected = false
        ready = false
        onLog?("[Discord] No running Discord instance found (checked discord-ipc-0…9 in \(root)).")
    }

    /// Sends the handshake and blocks briefly for Discord's reply (READY or
    /// an error frame). Without waiting for this, SET_ACTIVITY sent right
    /// after connecting was being silently dropped before Discord finished
    /// processing the handshake — the actual reason presence never showed up.
    private func handshakeAndWaitForAck() -> Bool {
        send(opcode: 0, payload: ["v": 1, "client_id": clientID])

        var header = [UInt8](repeating: 0, count: 8)
        let headerRead = recv(socketFD, &header, 8, 0)
        guard headerRead == 8 else { return false }

        let length = Int(header[4]) | Int(header[5]) << 8 | Int(header[6]) << 16 | Int(header[7]) << 24
        guard length > 0, length < 1_000_000 else { return false }

        var body = [UInt8](repeating: 0, count: length)
        let bodyRead = recv(socketFD, &body, length, 0)
        return bodyRead > 0
    }

    private func send(opcode: Int32, payload: [String: Any]) {
        guard connected, let data = try? JSONSerialization.data(withJSONObject: payload) else { return }

        var header = Data()
        var op = opcode.littleEndian
        var len = Int32(data.count).littleEndian
        withUnsafeBytes(of: &op) { header.append(contentsOf: $0) }
        withUnsafeBytes(of: &len) { header.append(contentsOf: $0) }

        let frame = header + data
        frame.withUnsafeBytes { raw in
            _ = write(socketFD, raw.baseAddress, raw.count)
        }
    }
}