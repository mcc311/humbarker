import BarCore
import ServiceManagement
import SwiftUI

/// What the settings window shows and changes.
@MainActor
final class SettingsModel: ObservableObject {
    let engine: Engine
    let api: WebAPI
    let network: LocalNetwork
    private let login = SpotifyLogin()
    private let defaults = UserDefaults.standard
    var preferencesChanged: () -> Void = {}
    @Published var loginError: String?
    @Published var connectError: String?
    @Published var isConnecting = false
    enum SearchSetup { case closed, create, paste }
    @Published var search = SearchSetup.closed
    /// Someone who has a Client ID only needs to connect again.
    func startSearchSetup() {
        if search == .closed, !WebAPI.isClientID(defaults.string(forKey: "clientID") ?? "") { search = .create }
    }
    /// A newer version of this app, once GitHub has one.
    @Published private(set) var newVersion: String?
    @Published private(set) var isCheckingApp = false
    @Published private(set) var appCheck: String?

    init(engine: Engine, api: WebAPI, network: LocalNetwork) { self.engine = engine; self.api = api; self.network = network }

    func refresh() { objectWillChange.send() }

    /// Raise this when the terms change, and everyone is asked again.
    private static let terms = 1
    var agreed: () -> Void = {}
    var hasAgreed: Bool { defaults.integer(forKey: "agreedTerms") >= Self.terms }
    func agree() {
        guard !hasAgreed else { return }
        defaults.set(Self.terms, forKey: "agreedTerms")
        refresh()
        agreed()
    }

    /// The daily check says nothing when it fails.
    func checkForNewApp(quietly: Bool = false) {
        guard !isCheckingApp else { return }
        isCheckingApp = true
        appCheck = nil
        Task {
            do {
                #if MOCK_ENGINE
                newVersion = try await AppRelease.newer(than: appVersion, send: Scenes.send)
                #else
                newVersion = try await AppRelease.newer(than: appVersion)
                #endif
                if !quietly, newVersion == nil { appCheck = L("已經是最新版。") }
            } catch { if !quietly { appCheck = error.localizedDescription } }
            isCheckingApp = false
        }
    }

    func connect(_ clientID: String) {
        guard !isConnecting else { return login.cancel() }
        guard WebAPI.isClientID(clientID) else { return connectError = L("Client ID 是 32 個英文和數字，請再複製一次") }
        isConnecting = true
        connectError = nil
        Task {
            do {
                let attempt = api.login(clientID: clientID)
                if let answer = try await login.open(attempt.url) { try await api.finish(attempt, with: answer); search = .closed }
            } catch { connectError = error.localizedDescription }
            isConnecting = false
        }
    }

    var showsTitle: Bool {
        get { defaults.object(forKey: "showsTitle") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "showsTitle"); refresh(); preferencesChanged() }
    }
    /// Messages from before stay in the old language, so they go.
    var language: String {
        get { Localization.language }
        set {
            Localization.language = newValue
            appCheck = nil; loginError = nil; connectError = nil
            refresh()
            preferencesChanged()
        }
    }
    /// 0 means never.
    var idleMinutes: Int {
        get { defaults.object(forKey: "idleMinutes") as? Int ?? 10 }
        set { defaults.set(newValue, forKey: "idleMinutes"); engine.idleLimit = idleLimit; refresh() }
    }
    var idleLimit: TimeInterval? { idleMinutes > 0 ? TimeInterval(idleMinutes * 60) : nil }

    var opensAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                loginError = nil
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch { loginError = L("無法變更：%@", error.localizedDescription) }
            refresh()
        }
    }
}

/// One thing to do at a time during setup, and one line for each part once it works.
struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @State private var key = ""
    @State private var keyError: String?
    @State private var isSaving = false
    @State private var isReplacingKey = false
    @State private var hasOpenedKeyPage = false
    /// Kept, because the login ends after 180 days and the Client ID does not.
    @AppStorage("clientID") private var clientID = ""
    @State private var newClientID = ""
    @State private var hasOpenedAppPage: Bool

    init(model: SettingsModel, hasKeyPage: Bool = false, hasAppPage: Bool = false) {
        self.model = model
        _hasOpenedAppPage = State(initialValue: hasAppPage)
        _hasOpenedKeyPage = State(initialValue: hasKeyPage)
    }

    private var engine: Engine { model.engine }

    var body: some View {
        Form {
            if !model.hasAgreed {
                Section { terms }
            } else if engine.isSetUp {
                Section { playback; library }
                general
            } else {
                Section { setup }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Before anything else

    private static let site = "https://humbarker.mcc311.me"

    private var terms: some View {
        Step(L("開始之前"), L("%@ 是非官方的 Spotify 播放器，用你自己的 Premium 帳號，只供個人使用。", appName)) {
            HStack(spacing: 16) {
                Link(L("使用條款"), destination: URL(string: "\(Self.site)/terms.html")!)
                Link(L("隱私權政策"), destination: URL(string: "\(Self.site)/privacy.html")!)
            }
            Button(L("同意並繼續"), action: model.agree).buttonStyle(.borderedProminent).controlSize(.large)
        }
    }

    // MARK: Setup

    @ViewBuilder private var setup: some View {
        if engine.build == nil {
            Step(1, of: 3, L("下載播放引擎"), L("由 Spotify 官方提供，約 11 MB。")) {
                if engine.phase == .installing { busy(L("下載中…")) } else { Button(L("下載")) { engine.install() }.buttonStyle(.borderedProminent).controlSize(.large) }
                failure
            }
        } else if !engine.store.hasKey {
            if hasOpenedKeyPage { Step(2, of: 3, L("貼上你的 key")) { keyEntry } }
            else { Step(2, of: 3, L("取得你的 key"), L("登入 Spotify，按「Generate API Key」，再複製。")) { keyEntry } }
        } else {
            Step(3, of: 3, L("在手機選這台 Mac"), L("手機連同一個 Wi-Fi，在 Spotify 點裝置圖示，選「%@」。", engine.deviceName)) { pairing }
        }
    }

    @ViewBuilder private var keyEntry: some View {
        if hasOpenedKeyPage {
            pasteRow("Soloist key", $key, isSecret: true, isBusy: isSaving, L("貼上並繼續"), L("繼續"), save)
            Button(L("再開一次網頁"), action: openKeyPage).buttonStyle(.link)
        } else {
            HStack {
                Button(L("打開網頁"), action: openKeyPage).buttonStyle(.borderedProminent)
                Button(L("我已經有 key")) { hasOpenedKeyPage = true }
            }.controlSize(.large)
        }
        keyPromise
        if let keyError { problem(keyError) }
    }

    @ViewBuilder private var pairing: some View {
        if model.network.isBlocked {
            problem(L("手機還找不到這台 Mac：要先允許 %@ 使用區域網路。打開後會自動繼續。", appName))
            Button(L("打開系統設定")) {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!)
            }.buttonStyle(.borderedProminent)
        } else {
            switch engine.phase {
            case .resting: Button(L("開始配對")) { engine.start() }.buttonStyle(.borderedProminent)
            case .failed: failure
            case .needsPairing: busy(L("等待手機…"))
            default: busy(L("準備中…"))
            }
        }
        Button(L("更換 key")) { isReplacingKey = true }.buttonStyle(.link)
        if isReplacingKey { replaceKey }
    }

    // MARK: Once it works

    private var playback: some View {
        VStack(alignment: .leading, spacing: 8) {
            Ready(L("播放#part")) {
                if engine.isUpdating { busy(L("檢查中…")) }
                more {
                    if let build = engine.build { Text(L("Soloist %@，會自動更新", build.version)) }
                    Button(L("檢查更新")) { Task { await engine.update(force: true) } }.disabled(engine.isUpdating)
                    Button(L("更換 key…")) { isReplacingKey = true }
                }
            }
            failure
            if let error = engine.updateError { problem(L("更新失敗：%@", error)) }
            if isReplacingKey { replaceKey }
        }
    }

    @ViewBuilder private var replaceKey: some View {
        pasteRow("Soloist key", $key, isSecret: true, isBusy: isSaving, L("貼上並儲存"), L("儲存"), save)
        HStack {
            Button(L("打開網頁"), action: openKeyPage)
            Button(L("取消")) { isReplacingKey = false; key = ""; keyError = nil }
        }.buttonStyle(.link)
        keyPromise
        if let keyError { problem(keyError) }
    }

    @ViewBuilder private var library: some View {
        if model.api.isConnected {
            VStack(alignment: .leading, spacing: 8) {
                Ready(L("搜尋和歌單")) {
                    if model.isConnecting { ProgressView().controlSize(.small) }
                    if model.isConnecting || model.api.needsNewLogin {
                        Button(model.isConnecting ? L("取消") : L("重新連結")) { model.connect(model.api.clientID ?? clientID) }.buttonStyle(.borderedProminent)
                    }
                    more {
                        Button(L("重新連結")) { model.connect(model.api.clientID ?? clientID) }.disabled(model.isConnecting)
                        Button(L("中斷連結")) { model.api.disconnect(); SearchHistory().clear() }
                    }
                }
                if model.api.needsNewLogin { caption(L("重新連結一次，就能用愛心和播放裝置。")) }
                if let error = model.connectError { problem(error) }
            }
        } else {
            switch model.search {
            case .closed:
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("搜尋和歌單"))
                            caption(L("選用，不設定也能播放。"))
                        }
                        Spacer()
                        if model.isConnecting { ProgressView().controlSize(.small) }
                        if WebAPI.isClientID(clientID) {
                            Button(model.isConnecting ? L("取消") : L("連結")) { model.connect(clientID) }.buttonStyle(.borderedProminent)
                        } else {
                            Button(L("設定")) { model.search = .create }
                        }
                    }
                    if let error = model.connectError { problem(error) }
                    if WebAPI.isClientID(clientID), !model.isConnecting { Button(L("改用別的 Client ID")) { model.search = .paste }.buttonStyle(.link) }
                }
            case .create:
                Step(1, of: 2, L("建立搜尋用的 app"), L("把這三格貼到網頁上。Redirect URI 貼好要按「Add」，最後勾選同意並存檔。")) {
                    VStack(spacing: 0) {
                        ForEach(Self.appFields, id: \.name) { field in
                            if field.name != Self.appFields[0].name { SwiftUI.Divider() }
                            CopyRow(name: field.name, value: field.value)
                        }
                    }
                    .padding(.horizontal, 12)
                    .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
                    HStack {
                        if hasOpenedAppPage {
                            Button(L("建好了，下一步")) { model.search = .paste }.buttonStyle(.borderedProminent)
                            Button(L("再開一次網頁"), action: openAppPage)
                        } else {
                            Button(L("打開網頁"), action: openAppPage).buttonStyle(.borderedProminent)
                            Button(L("我已經有 Client ID")) { model.search = .paste }
                        }
                        Spacer()
                        Button(L("取消")) { model.search = .closed }
                    }.controlSize(.large)
                }
            case .paste:
                Step(2, of: 2, L("貼上 Client ID"), L("在剛建立的 app 複製 Client ID。")) {
                    pasteRow("Client ID", $newClientID, isSecret: false, isBusy: model.isConnecting, L("貼上並連結"), L("連結"), connect)
                    HStack {
                        Button(L("返回")) { model.search = .create }.disabled(model.isConnecting)
                        Button(L("取消")) {
                            if model.isConnecting { model.connect("") }
                            model.search = .closed
                        }
                    }.buttonStyle(.link)
                    promise(L("登入資料只存在這台 Mac，我們不會儲存或回傳。"))
                    if let error = model.connectError { problem(error) }
                }
            }
        }
    }

    // MARK: Actions

    /// The clipboard is read only when the button is pressed.
    private static var clipboard: String { NSPasteboard.general.string(forType: .string) ?? "" }

    private func connect() {
        let value = Self.trim(newClientID.isEmpty ? Self.clipboard : newClientID)
        guard WebAPI.isClientID(value) else { model.connectError = L("這不是 Client ID。它是 32 個英文和數字，請再複製一次。"); return }
        newClientID = value
        clientID = value
        model.connect(value)
    }

    /// What Spotify's page asks for, by the names it uses. It cannot be filled in from here, and refuses names that start with "Spot".
    private static let appFields = [(name: "App name", value: appName), (name: "App description", value: "Search for \(appName)"), (name: "Redirect URI", value: WebAPI.redirect)]

    private func openAppPage() {
        model.connectError = nil
        hasOpenedAppPage = true
        NSWorkspace.shared.open(URL(string: "https://developer.spotify.com/dashboard/create")!)
    }

    private func openKeyPage() {
        hasOpenedKeyPage = true
        NSWorkspace.shared.open(URL(string: "https://developer.spotify.com/dashboard/soloist")!)
    }

    private static func trim(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        guard !isSaving else { return }
        let value = Self.trim(key.isEmpty ? Self.clipboard : key)
        // Whatever else was copied last must not end up as the key.
        guard value.count >= 16, !value.contains(where: \.isWhitespace), !value.contains("://") else {
            keyError = L("剪貼簿裡不是 key，請在網頁再複製一次。")
            return
        }
        isSaving = true
        keyError = nil
        Task {
            do {
                try await engine.save(key: value)
                key = ""
                isReplacingKey = false
            } catch { keyError = error.localizedDescription }
            isSaving = false
        }
    }

    // MARK: General

    private var general: some View {
        Section(L("一般")) {
            Picker(L("語言"), selection: $model.language) {
                Text(L("跟隨系統")).tag("")
                ForEach(Localization.names, id: \.0) { Text($0.1).tag($0.0) }
            }
            Toggle(L("在 menubar 顯示歌名"), isOn: $model.showsTitle)
            Toggle(L("開機時自動啟動"), isOn: $model.opensAtLogin)
            if let error = model.loginError { problem(error) }
            VStack(alignment: .leading, spacing: 6) {
                Picker(L("沒在播放時關閉引擎"), selection: $model.idleMinutes) {
                    ForEach([5, 10, 30], id: \.self) { Text(L("%@ 分鐘後", $0)).tag($0) }
                    Text(L("永不")).tag(0)
                }
                caption(L("關閉時手機找不到這台 Mac，按播放就會恢復。"))
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("\(appName) \(appVersion)")
                    Spacer()
                    if model.isCheckingApp { busy(L("檢查中…")) }
                    else if let version = model.newVersion { Link(L("下載 %@", version), destination: AppRelease.page).buttonStyle(.borderedProminent) }
                    else { Button(L("檢查更新")) { model.checkForNewApp() } }
                }
                if let text = model.appCheck { caption(text) }
            }
            HStack(spacing: 16) {
                Link(L("使用條款"), destination: URL(string: "\(Self.site)/terms.html")!)
                Link(L("隱私權政策"), destination: URL(string: "\(Self.site)/privacy.html")!)
            }.font(.caption)
        }
    }

    // MARK: Pieces

    /// With nothing typed, the button takes what was copied.
    private func pasteRow(_ name: String, _ text: Binding<String>, isSecret: Bool, isBusy: Bool, _ paste: String, _ go: String, _ action: @escaping () -> Void) -> some View {
        HStack {
            Group {
                if isSecret { SecureField(name, text: text, prompt: Text(name)) } else { TextField(name, text: text, prompt: Text(name)) }
            }
            .labelsHidden().textFieldStyle(.roundedBorder).onSubmit(action)
            if isBusy { ProgressView().controlSize(.small) }
            Button(text.wrappedValue.isEmpty ? paste : go, action: action).buttonStyle(.borderedProminent).disabled(isBusy)
        }
    }

    private func more(@ViewBuilder _ items: () -> some View) -> some View {
        Menu(content: items) { Image(systemName: "ellipsis.circle").accessibilityLabel(L("更多")) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    }

    private func busy(_ text: String) -> some View {
        HStack(spacing: 6) { ProgressView().controlSize(.small); Text(text).foregroundStyle(.secondary) }
    }

    @ViewBuilder private var failure: some View {
        if case .failed(let reason) = engine.phase {
            HStack {
                problem(reason)
                if engine.build != nil { Button(L("重試")) { engine.start() }.controlSize(.small) }
            }
        }
    }

    private var keyPromise: some View { promise(L("你的 key 只存在這台 Mac，我們不會儲存或回傳。")) }

    /// What happens to a secret, as easy to read as the step itself.
    private func promise(_ text: String) -> some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "lock.fill").foregroundStyle(.green) }
            .fontWeight(.medium)
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.caption).fontWeight(.regular).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
    private func problem(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
    }
}

/// Something to paste elsewhere.
private struct CopyRow: View {
    let name: String, value: String
    @State private var isCopied = false

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.caption).foregroundStyle(.secondary)
                Text(value).textSelection(.enabled)
            }
            Spacer()
            Button(isCopied ? L("已複製") : L("複製")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(value, forType: .string)
                isCopied = true
            }
            .accessibilityLabel("\(isCopied ? L("已複製") : L("複製")) \(name)")
        }
        .padding(.vertical, 8)
    }
}

/// The one step to do now.
private struct Step<Content: View>: View {
    let place: (number: Int, count: Int)?, title: String, text: String?
    let content: Content

    init(_ number: Int, of count: Int, _ title: String, _ text: String? = nil, @ViewBuilder content: () -> Content) {
        place = (number, count); self.title = title; self.text = text; self.content = content()
    }

    init(_ title: String, _ text: String, @ViewBuilder content: () -> Content) {
        place = nil; self.title = title; self.text = text; self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let place { dots(place.number, place.count) }
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.title2.weight(.semibold))
                if let text { Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }

    private func dots(_ number: Int, _ count: Int) -> some View {
        HStack(spacing: 5) {
            ForEach(1...count, id: \.self) { index in
                Capsule().fill(index <= number ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary)).frame(width: index == number ? 20 : 7, height: 7)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(L("第 %1$@ 步，共 %2$@ 步", number, count))
    }
}

/// A part that works, with what can be done to it on the right.
private struct Ready<Trailing: View>: View {
    let title: String
    let trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing) { self.title = title; self.trailing = trailing() }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel(L("完成"))
            Text(title)
            Spacer()
            trailing
        }
        .frame(minHeight: 24)
    }
}
