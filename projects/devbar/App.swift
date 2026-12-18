import SwiftUI
import Network
import ServiceManagement
import UserNotifications

@MainActor final class Store: ObservableObject {
    @Published private(set) var sites: [String] { didSet { UserDefaults.standard.set(sites, forKey: "sites") } }
    @Published private(set) var repos: [String] { didSet { UserDefaults.standard.set(repos, forKey: "repos") } }
    @Published private(set) var health: [String: Health] = [:]
    @Published private(set) var runs: [String: Run] = [:]
    @Published private(set) var docker = DockerState.missing
    @Published private(set) var busy: Set<String> = []
    @Published private(set) var refreshing = false
    @Published private(set) var online = true
    @Published var message: String?

    private let network = NWPathMonitor()
    private var lastRuns = Date.distantPast

    init() {
        sites = UserDefaults.standard.stringArray(forKey: "sites") ?? []
        repos = UserDefaults.standard.stringArray(forKey: "repos") ?? []
        network.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in self?.online = path.status == .satisfied }
        }
        network.start(queue: .main)
        Task {
            while true {
                await refresh()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    var problems: Int {
        var n = online ? health.values.filter(\.isDown).count : 0
        n += runs.values.filter { $0.state == .failed }.count
        if case .ready(let list) = docker { n += list.filter(\.broken).count }
        return n
    }

    func refresh(force: Bool = false) async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        await refreshDocker()
        guard online else { return }

        await withTaskGroup(of: (String, Health).self) { group in
            for s in sites {
                guard let t = Target.parse(s) else { continue }
                group.addTask { (s, await Checker.check(t)) }
            }
            for await (s, h) in group where sites.contains(s) && online { update(s, h) }
        }

        // Без входу GitHub дозволяє 60 запитів на годину, тому для багатьох репозиторіїв питаємо рідше.
        let gap = max(300, Double(repos.count) * 75)
        if force || Date().timeIntervalSince(lastRuns) >= gap {
            lastRuns = Date()
            for r in repos { await refreshRepo(r) }
        }
    }

    private func refreshRepo(_ r: String) async {
        let run = await GitHub.latest(r)
        guard repos.contains(r) else { return }
        if let old = runs[r], old.state != .failed, run.state == .failed { notify("\(r): збірка впала", run.title) }
        runs[r] = run
    }

    func refreshDocker() async {
        docker = await Docker.find()?.list() ?? .missing
    }

    private func update(_ s: String, _ new: Health) {
        let old = health[s]
        health[s] = new
        if case .down(let why) = new, old?.isDown != true { notify("\(s) не працює", why) }
        if case .up = new, old?.isDown == true { notify("\(s) знову працює", "") }
    }

    func add(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let t = Target.parse(text) else {
            message = "Введи site.com, server.com:22 або owner/repo"
            return false
        }
        message = nil
        // Дозвіл на сповіщення просимо лише тоді, коли вже є про що сповіщати.
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        if case .repo(let r) = t {
            guard !repos.contains(r) else { return true }
            repos.append(r)
            Task { await refreshRepo(r) }
        } else {
            guard !sites.contains(text) else { return true }
            sites.append(text)
            health[text] = .checking
            Task {
                let h = await Checker.check(t)
                if sites.contains(text) { update(text, h) }
            }
        }
        return true
    }

    func remove(_ s: String) {
        sites.removeAll { $0 == s }; repos.removeAll { $0 == s }
        health[s] = nil; runs[s] = nil
    }

    func act(_ action: String, _ c: Container) {
        guard let d = Docker.find(), busy.insert(c.id).inserted else { return }
        Task {
            message = await d.act(action, c.id)
            await refreshDocker()
            busy.remove(c.id)
        }
    }

    private func notify(_ title: String, _ body: String) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let n = UNMutableNotificationContent()
        n.title = title; n.body = body; n.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: n, trigger: nil))
    }
}

struct Row<Trailing: View>: View {
    var color: Color, title: String, detail: String
    var open: URL?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(1).truncationMode(.middle)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .onTapGesture { if let open { NSWorkspace.shared.open(open) } }
            .accessibilityElement(children: .combine)
            trailing.buttonStyle(.borderless)
        }
        .padding(.vertical, 3)
    }
}

struct Panel: View {
    @ObservedObject var store: Store
    @State private var input = ""
    @State private var atLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(summary).font(.headline)
                Spacer()
                if store.refreshing { ProgressView().controlSize(.small) }
                Button("Оновити", systemImage: "arrow.clockwise") { Task { await store.refresh(force: true) } }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).disabled(store.refreshing).help("Оновити все")
            }
            section("Сайти й сервери") {
                if store.sites.isEmpty { hint("Додай сайт або сервер у полі нижче") }
                ForEach(store.sites, id: \.self) { s in
                    let (color, detail) = describe(store.health[s] ?? .checking)
                    Row(color: color, title: s, detail: detail, open: link(s)) { removeButton(s) }
                }
            }
            section("GitHub Actions") {
                if store.repos.isEmpty { hint("Додай публічний репозиторій: owner/repo") }
                ForEach(store.repos, id: \.self) { r in
                    let run = store.runs[r]
                    Row(color: color(run?.state), title: r, detail: run?.title ?? "Перевіряю…",
                        open: run?.url ?? URL(string: "https://github.com/\(r)/actions")) { removeButton(r) }
                }
            }
            section("Docker") { dockerRows }

            TextField("site.com, server.com:22 або owner/repo", text: $input)
                .textFieldStyle(.roundedBorder)
                .onSubmit { if store.add(input) { input = "" } }
            if let m = store.message { Text(m).font(.caption).foregroundStyle(.red).lineLimit(3) }
            Divider()
            HStack {
                Toggle("Запускати при вході", isOn: $atLogin).toggleStyle(.checkbox)
                Spacer()
                Button("Вийти") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 340)
        .onAppear { Task { await store.refreshDocker() } }
        .onChange(of: atLogin) {
            do { try atLogin ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
            catch { store.message = "Автозапуск не змінено: \(error.localizedDescription)" }
            let actual = SMAppService.mainApp.status == .enabled
            if actual != atLogin { atLogin = actual }
        }
    }

    private var summary: String {
        if !store.online { return "Немає інтернету" }
        return store.problems == 0 ? "Проблем немає" : "Проблем: \(store.problems)"
    }

    @ViewBuilder private var dockerRows: some View {
        switch store.docker {
        case .missing: hint("Docker не встановлено")
        case .stopped: hint("Docker не запущено")
        case .ready(let list):
            if list.isEmpty { hint("Контейнерів немає") }
            ForEach(list) { c in
                Row(color: c.broken ? .red : c.running ? .green : .gray, title: c.name, detail: c.status, open: nil) {
                    if store.busy.contains(c.id) {
                        ProgressView().controlSize(.small)
                    } else if c.running {
                        icon("Перезапустити \(c.name)", "arrow.clockwise") { store.act("restart", c) }
                        icon("Зупинити \(c.name)", "stop.fill") { store.act("stop", c) }
                    } else {
                        icon("Запустити \(c.name)", "play.fill") { store.act("start", c) }
                    }
                }
            }
        }
    }

    private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }
    private func hint(_ s: String) -> some View { Text(s).font(.callout).foregroundStyle(.secondary).padding(.vertical, 3) }
    private func icon(_ title: String, _ name: String, _ run: @escaping () -> Void) -> some View {
        Button(title, systemImage: name, action: run).labelStyle(.iconOnly).help(title)
    }
    private func removeButton(_ s: String) -> some View { icon("Прибрати \(s)", "xmark") { store.remove(s) } }
    private func link(_ s: String) -> URL? { if case .web(let u)? = Target.parse(s) { u } else { nil } }
    private func color(_ s: Run.State?) -> Color {
        switch s { case .ok: .green; case .failed: .red; case .running: .blue; default: .gray }
    }
    private func describe(_ h: Health) -> (Color, String) {
        switch h {
        case .checking: (.gray, "Перевіряю…")
        case .up(let ms): (.green, "Працює · \(ms) мс")
        case .down(let why): (.red, why)
        }
    }
}

#if !PREVIEW
@main struct DevBarApp: App {
    @StateObject private var store = Store()
    var body: some Scene {
        MenuBarExtra {
            Panel(store: store)
        } label: {
            Image(systemName: store.problems > 0 ? "exclamationmark.triangle.fill" : "server.rack")
                .accessibilityLabel("DevBar")
            if store.problems > 0 { Text("\(store.problems)") }
        }
        .menuBarExtraStyle(.window)
    }
}
#endif
