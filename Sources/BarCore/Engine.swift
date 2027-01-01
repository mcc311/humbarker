import Foundation
import Network

/// Runs Soloist, talks to it, stops it when nothing plays, and keeps it up to date.
@MainActor
public final class Engine {
    public enum Phase: Equatable, Sendable {
        case needsSoloist, installing, needsKey, starting, needsPairing, ready
        /// Soloist is stopped to free its memory. `play()` starts it again.
        case resting
        case failed(String)
    }

    public private(set) var phase = Phase.resting
    public private(set) var player = Player()
    public private(set) var build: SoloistBuild?
    public private(set) var updateError: String?
    public private(set) var isUpdating = false
    /// Downloaded, has a key and is paired: nothing left to set up.
    public var isSetUp: Bool { build != nil && store.hasKey && store.isPaired }
    public var onChange: (() -> Void)?

    /// Seconds without playback before Soloist is stopped. nil keeps it running.
    public var idleLimit: TimeInterval? { didSet { idleTimer?.invalidate(); idleTimer = nil; armIdleTimer() } }

    public let store: SoloistStore
    public let deviceName: String
    private let pairingGrace: TimeInterval
    private let resumeGrace: TimeInterval

    private var process: Process?
    private var socket: NWConnection?
    /// Changes at every launch and stop, so late callbacks of an old run are ignored.
    private var run = 0
    private var stopping = false
    private var startAfterStop = false
    private var pendingPlay = false
    private var restartForUpdate = false
    private var loggedIn = false
    private var crashes = 0
    private var idleTimer: Timer?

    /// How loud Spotify plays here. Starts at full, so that the speakers or the Mac set the loudness.
    public private(set) var volume: Int

    public init(store: SoloistStore, deviceName: String, volume: Int = 100, idleLimit: TimeInterval? = 600,
                pairingGrace: TimeInterval = 4, resumeGrace: TimeInterval = 3) {
        self.store = store
        self.deviceName = deviceName
        self.volume = volume
        self.idleLimit = idleLimit
        self.pairingGrace = pairingGrace
        self.resumeGrace = resumeGrace
        build = store.current
    }

    public var isRunning: Bool { process != nil }
    var processID: pid_t? { process?.processIdentifier }

    // MARK: Start and stop

    public func start() {
        if stopping { startAfterStop = true; return }
        guard process == nil, phase != .starting, phase != .installing else { return }
        build = store.current
        guard let build else { return set(.needsSoloist) }
        if build.isExpired() { return install() }
        guard store.hasKey else { return set(.needsKey) }
        set(.starting)
        run += 1
        let mine = run
        Task {
            guard await store.verified(build) else {
                if run == mine { set(.failed(SoloistError.signature.localizedDescription)) }
                return
            }
            guard run == mine else { return }
            launch(build)
        }
    }

    private func launch(_ build: SoloistBuild) {
        do {
            try store.prepare()
            store.stopOrphan()
            let portFile = store.data.appending(path: "ws.port")
            try? FileManager.default.removeItem(at: portFile)
            let child = Process()
            child.executableURL = store.executable(build)
            child.arguments = ["--device-name", deviceName, "--data-dir", store.data.path, "--cache-dir", store.cache.path,
                               "--cache-size", "256", "--initial-volume", String(volume), "--ws", "127.0.0.1:0"]
            child.standardInput = FileHandle.nullDevice
            child.standardOutput = FileHandle.nullDevice
            child.standardError = FileHandle.nullDevice
            child.terminationHandler = { [weak self] ended in
                let status = ended.terminationStatus
                Task { @MainActor in self?.exited(status) }
            }
            try child.run()
            process = child
            store.removeOldBuilds(keeping: build)
            let mine = run
            Task { await connect(portFile, mine) }
        } catch {
            set(.failed(L("無法啟動 Soloist：%@", error.localizedDescription)))
        }
    }

    /// Stops Soloist and frees its memory. What was playing stays on screen.
    public func rest() {
        if player.status != .idle { player.status = .paused }
        player.isActive = false
        guard process != nil else { return }
        stop()
        set(.resting)
    }

    /// Starts Soloist over, for example so that it announces itself on the network again.
    public func restart() {
        guard process != nil else { return start() }
        stop()
        set(.starting)
        startAfterStop = true
    }

    private func stop() {
        run += 1
        loggedIn = false
        idleTimer?.invalidate(); idleTimer = nil
        socket?.cancel(); socket = nil
        guard let process, !stopping else { return }
        stopping = true
        process.terminate()
        let pid = process.processIdentifier
        Task {
            try? await Task.sleep(for: .seconds(4))
            if self.process?.processIdentifier == pid { kill(pid, SIGKILL) }
        }
    }

    /// For quitting: waits, so no Soloist outlives the app.
    public func shutdown() {
        startAfterStop = false
        guard let child = process else { return }
        stop()
        for _ in 0..<30 where child.isRunning { usleep(100_000) }
        if child.isRunning { kill(child.processIdentifier, SIGKILL) }
    }

    private func exited(_ status: Int32) {
        process = nil
        socket?.cancel(); socket = nil
        loggedIn = false
        if stopping {
            stopping = false
            if startAfterStop { startAfterStop = false; phase = .resting; start() }
            return
        }
        run += 1
        player.isActive = false
        if status == 10 { phase = .resting; return install() }
        crashes += 1
        guard crashes <= 3 else { return set(.failed(L("Soloist 一直意外結束（代碼 %@），請確認 key 是否正確", status))) }
        set(.starting)
        let mine = run
        Task {
            try? await Task.sleep(for: .seconds(Double(crashes)))
            if run == mine { phase = .resting; start() }
        }
    }

    // MARK: WebSocket

    private func connect(_ portFile: URL, _ mine: Int) async {
        for _ in 0..<150 {
            guard run == mine else { return }
            if let text = try? String(contentsOf: portFile, encoding: .utf8),
               let port = UInt16(text.trimmingCharacters(in: .whitespacesAndNewlines)), port > 0 {
                return open(port, mine, tries: 0)
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard run == mine else { return }
        stop()
        set(.failed(L("Soloist 沒有回應")))
    }

    private func open(_ port: UInt16, _ mine: Int, tries: Int) {
        let parameters = NWParameters.tcp
        parameters.defaultProtocolStack.applicationProtocols.insert(NWProtocolWebSocket.Options(), at: 0)
        let link = NWConnection(to: .url(URL(string: "ws://127.0.0.1:\(port)/")!), using: parameters)
        socket = link
        link.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self, self.run == mine, self.socket === link else { return }
                switch state {
                case .ready: self.receive(link, mine)
                case .failed, .waiting: self.reopen(link, port, mine, tries)
                default: break
                }
            }
        }
        link.start(queue: .main)
    }

    private func reopen(_ link: NWConnection, _ port: UInt16, _ mine: Int, _ tries: Int) {
        guard run == mine, socket === link else { return }
        link.cancel(); socket = nil
        guard tries < 10 else {
            stop()
            return set(.failed(L("和 Soloist 的連線中斷")))
        }
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            if run == mine, process != nil { open(port, mine, tries: tries + 1) }
        }
    }

    private func receive(_ link: NWConnection, _ mine: Int) {
        link.receiveMessage { [weak self] data, _, _, error in
            MainActor.assumeIsolated {
                guard let self, self.run == mine, self.socket === link else { return }
                guard error == nil, let data, !data.isEmpty else {
                    if case .hostPort(_, let port)? = link.currentPath?.remoteEndpoint { self.reopen(link, port.rawValue, mine, 0) }
                    else { self.stop(); self.set(.failed(L("和 Soloist 的連線中斷"))) }
                    return
                }
                self.handle(data)
                self.receive(link, mine)
            }
        }
    }

    private func handle(_ data: Data) {
        guard let event = try? JSONDecoder().decode(ServerEvent.self, from: data) else { return }
        let before = player
        player.apply(event)
        if event.volume != nil { volume = player.volume }
        if event.type == "auth_state", let value = event.logged_in {
            loggedIn = value
            if value {
                crashes = 0
                store.isPaired = true
                set(.ready)
                if pendingPlay { resume() }
            } else {
                // A stored session takes a moment to come back, so do not ask to pair right away.
                let mine = run
                Task {
                    try? await Task.sleep(for: .seconds(pairingGrace))
                    if run == mine, !loggedIn { store.isPaired = false; set(.needsPairing) }
                }
            }
        }
        if player.isPlayingHere { idleTimer?.invalidate(); idleTimer = nil }
        armIdleTimer()
        if player != before { onChange?() }
    }

    private func send(_ command: String, _ fields: [String: Any] = [:]) {
        guard let socket, loggedIn else { return }
        var body = fields
        body["type"] = "command"
        body["command"] = command
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return }
        let context = NWConnection.ContentContext(identifier: "command", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
        socket.send(content: data, contentContext: context, completion: .idempotent)
    }

    // MARK: Controls

    public func togglePlay() { player.isPlayingHere ? pause() : play() }

    public func play() {
        if loggedIn { return player.isPlayingElsewhere ? takeOver() : send("play") }
        pendingPlay = true
        start()
    }

    /// "play" would only reach the device that has the music, so move the music here first.
    private func takeOver() {
        pendingPlay = true
        let mine = run
        send("activate")
        Task {
            try? await Task.sleep(for: .seconds(resumeGrace))
            guard run == mine, pendingPlay else { return }
            pendingPlay = false
            if loggedIn, player.isActive, !player.isPlayingHere { send("play") }
        }
    }

    /// Plays a song, playlist, album or artist on this Mac.
    public func play(uri: String) async {
        guard await becomeReady() else { return }
        if !player.isActive {
            send("activate")
            await until(resumeGrace) { player.isActive }
        }
        guard !Task.isCancelled else { return }
        send("play", ["uri": uri])
    }

    /// Starts Soloist if it rests, and waits until it can take commands. False when it cannot, or when the task is cancelled.
    public func becomeReady() async -> Bool {
        pendingPlay = false
        if !loggedIn { start() }
        await until(15) { loggedIn }
        return loggedIn && !Task.isCancelled
    }

    /// How Spotify's Web API knows this Mac.
    public var deviceID: String? {
        guard let text = try? String(contentsOf: store.data.appending(path: ".device_id"), encoding: .utf8) else { return nil }
        let id = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return id.isEmpty ? nil : id
    }

    private func until(_ seconds: TimeInterval, _ test: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !test(), !Task.isCancelled, Date() < end { try? await Task.sleep(for: .milliseconds(50)) }
    }

    public func pause() { pendingPlay = false; send("pause") }
    public func next() { send("skip_next") }
    public func previous() { send("skip_prev") }
    public func seek(to seconds: TimeInterval) { send("seek", ["position_ms": Int(max(0, seconds) * 1000)]) }

    public func setVolume(_ value: Int) {
        volume = min(100, max(0, value))
        player.volume = volume
        send("set_volume", ["volume": volume])
    }

    public func toggleShuffle() {
        guard loggedIn else { return }
        player.shuffles.toggle()
        send("set_shuffle", ["enabled": player.shuffles])
        onChange?()
    }

    /// Off, then the whole list, then this song.
    public func cycleRepeat() {
        guard loggedIn else { return }
        player.repeats = switch player.repeats { case .off: .context; case .context: .track; case .track: .off }
        // The one to turn off goes first, since Soloist has a switch for each.
        if player.repeats == .track {
            send("set_repeat_context", ["enabled": false]); send("set_repeat_track", ["enabled": true])
        } else {
            send("set_repeat_track", ["enabled": false]); send("set_repeat_context", ["enabled": player.repeats == .context])
        }
        onChange?()
    }

    /// Makes this Mac the device that Spotify plays on. What was paused stays paused.
    public func moveHere() async {
        if player.isPlayingElsewhere { return play() }
        guard await becomeReady(), !player.isActive else { return }
        send("activate")
    }

    /// After a rest: ask to resume, and if nothing starts, start what was playing before.
    private func resume() {
        pendingPlay = false
        let last = player.contextURI.isEmpty ? player.uri : player.contextURI
        let mine = run
        send("play")
        Task {
            try? await Task.sleep(for: .seconds(resumeGrace))
            if run == mine, loggedIn, !player.isPlayingHere, !last.isEmpty { send("play", ["uri": last]) }
        }
    }

    // MARK: Idle

    private func armIdleTimer() {
        guard idleTimer == nil, loggedIn, !player.isPlayingHere else { return }
        guard let limit = idleLimit ?? (restartForUpdate ? 600 : nil) else { return }
        let timer = Timer(timeInterval: limit, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.idleTimer = nil
                guard !self.player.isPlayingHere else { return }
                self.rest()
                if self.idleLimit == nil { self.start() }
                self.restartForUpdate = false
            }
        }
        timer.tolerance = limit * 0.1
        RunLoop.main.add(timer, forMode: .common)
        idleTimer = timer
    }

    // MARK: Setup and updates

    /// The first download, or replacing a build that expired. Starts Soloist afterwards.
    public func install() {
        guard phase != .installing, process == nil else { return }
        set(.installing)
        Task {
            do {
                build = try await store.install()
                phase = .resting
                start()
            } catch {
                set(.failed(error.localizedDescription))
            }
        }
    }

    /// Fetches a newer build in the background. It takes over the next time Soloist starts.
    public func update(force: Bool = false) async {
        guard let old = store.current, phase != .installing, !isUpdating, force || old.isDue() else { return }
        isUpdating = true
        onChange?()
        defer { isUpdating = false; onChange?() }
        do {
            let new = try await store.install()
            updateError = nil
            if new != old {
                build = new
                restartForUpdate = isRunning
                armIdleTimer()
            }
        } catch {
            updateError = error.localizedDescription
        }
    }

    public func save(key: String) async throws {
        guard let build = store.current else { return set(.needsSoloist) }
        if process != nil { stop() }
        while process != nil { try? await Task.sleep(for: .milliseconds(50)) }
        do {
            try await store.save(key: key, with: build)
        } catch {
            set(store.hasKey ? .resting : .needsKey)
            throw error
        }
        crashes = 0
        phase = .resting
        start()
    }

    private func set(_ value: Phase) {
        phase = value
        onChange?()
    }
}
