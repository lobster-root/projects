import Foundation
import Network

// MARK: - Що ввів користувач

enum Target: Equatable {
    case web(URL)                       // https://site.com
    case tcp(host: String, port: UInt16) // server.com:22
    case repo(String)                   // owner/name

    static func parse(_ raw: String) -> Target? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }

        if let m = text.wholeMatch(of: /(?:https?:\/\/)?(?:www\.)?github\.com\/([A-Za-z0-9-]+)\/([A-Za-z0-9._-]+?)(?:\.git)?(?:\/.*)?/) {
            return .repo("\(m.1)/\(m.2)")
        }
        if text.contains("://") {
            guard let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                  let host = url.host(), !host.isEmpty else { return nil }
            return .web(url)
        }
        // У власника на GitHub не буває крапок, тож site.com/page сюди не потрапить.
        if text.wholeMatch(of: /[A-Za-z0-9-]+\/[A-Za-z0-9._-]+/) != nil { return .repo(text) }
        if let m = text.wholeMatch(of: /([A-Za-z0-9.-]+):([0-9]{1,5})/) {
            guard let port = UInt16(m.2), port > 0 else { return nil }
            return .tcp(host: String(m.1), port: port)
        }
        guard text.wholeMatch(of: /[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+(\/.*)?/) != nil,
              let url = URL(string: "https://" + text) else { return nil }
        return .web(url)
    }
}

// MARK: - Сайти й сервери

enum Health: Equatable {
    case checking
    case up(ms: Int)
    case down(String)
    var isDown: Bool { if case .down = self { true } else { false } }
}

enum Checker {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    /// Одна випадкова помилка ще не аварія: перед тим як казати «не працює», пробуємо вдруге.
    static func check(_ target: Target) async -> Health {
        let first = await once(target)
        guard first.isDown else { return first }
        try? await Task.sleep(for: .seconds(3))
        return await once(target)
    }

    static func once(_ target: Target) async -> Health {
        let start = ContinuousClock.now
        let error: String?
        switch target {
        case .web(let url): error = await web(url)
        case .tcp(let host, let port): error = await tcp(host, port)
        case .repo: return .checking
        }
        if let error { return .down(error) }
        let d = (ContinuousClock.now - start).components
        return .up(ms: Int(d.seconds) * 1000 + Int(d.attoseconds / 1_000_000_000_000_000))
    }

    private static func web(_ url: URL) async -> String? {
        do {
            let (bytes, response) = try await session.bytes(from: url) // чекаємо лише заголовки
            bytes.task.cancel()
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            return (200..<400).contains(code) ? nil : "HTTP \(code)"
        } catch let e as URLError {
            switch e.code {
            case .timedOut: return "Не відповідає"
            case .cannotFindHost, .dnsLookupFailed: return "Домен не знайдено"
            case .cannotConnectToHost: return "З'єднання відхилено"
            case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot,
                 .serverCertificateNotYetValid, .secureConnectionFailed: return "Проблема з сертифікатом"
            default: return "Помилка \(e.code.rawValue)"
            }
        } catch { return "Помилка" }
    }

    private static func tcp(_ host: String, _ port: UInt16) async -> String? {
        let c = NWConnection(host: .init(host), port: .init(rawValue: port)!, using: .tcp)
        let queue = DispatchQueue(label: "tcp")
        return await withCheckedContinuation { done in
            var finished = false // змінюється лише в queue
            func finish(_ e: String?) {
                guard !finished else { return }
                finished = true
                c.cancel()
                done.resume(returning: e)
            }
            c.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(nil)
                case .waiting(.dns), .failed(.dns): finish("Домен не знайдено")
                case .waiting, .failed: finish("Порт закритий")
                default: break
                }
            }
            c.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 8) { finish("Не відповідає") }
        }
    }
}

// MARK: - GitHub Actions

struct Run: Equatable {
    enum State { case ok, failed, running, other }
    var state: State, title: String, url: URL?
}

enum GitHub {
    private struct Reply: Decodable {
        struct Item: Decodable {
            var name: String?, status: String?, conclusion: String?, head_branch: String?, html_url: String?
        }
        var workflow_runs: [Item]
    }

    static func decode(_ data: Data) throws -> Run {
        guard let r = try JSONDecoder().decode(Reply.self, from: data).workflow_runs.first else {
            return Run(state: .other, title: "Запусків ще не було", url: nil)
        }
        let state: Run.State = switch (r.status, r.conclusion) {
        case ("completed", "success"): .ok
        case ("completed", "failure"), ("completed", "timed_out"), ("completed", "startup_failure"): .failed
        case ("completed", _): .other
        default: .running
        }
        let url = r.html_url.flatMap(URL.init).flatMap { $0.scheme == "https" && $0.host() == "github.com" ? $0 : nil }
        return Run(state: state, title: [r.name, r.head_branch].compactMap { $0 }.joined(separator: " · "), url: url)
    }

    static func latest(_ repo: String) async -> Run {
        func fail(_ s: String) -> Run { Run(state: .other, title: s, url: nil) }
        var q = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/actions/runs?per_page=1")!)
        q.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        q.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: q) else { return fail("GitHub недоступний") }
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return (try? decode(data)) ?? fail("Незрозуміла відповідь")
        case 404: return fail("Не знайдено або приватний")
        case 403, 429: return fail("Ліміт GitHub, спробую пізніше")
        default: return fail("GitHub недоступний")
        }
    }
}

// MARK: - Docker

struct Container: Decodable, Identifiable, Equatable {
    var id: String, name: String, state: String, status: String
    enum CodingKeys: String, CodingKey { case id = "ID", name = "Names", state = "State", status = "Status" }
    var running: Bool { state == "running" }
    var broken: Bool { state == "restarting" || state == "dead" || status.contains("(unhealthy)") }
}

enum DockerState: Equatable { case missing, stopped, ready([Container]) }

struct Docker {
    var path: String

    static func find() -> Docker? {
        let home = NSHomeDirectory()
        // Нестандартний шлях: defaults write local.devbar dockerPath /шлях/до/docker
        let custom = UserDefaults.standard.string(forKey: "dockerPath").map { [$0] } ?? []
        return (custom + ["/usr/local/bin/docker", "/opt/homebrew/bin/docker", "\(home)/.orbstack/bin/docker", "\(home)/.docker/bin/docker",
                "/Applications/Docker.app/Contents/Resources/bin/docker"])
            .first(where: FileManager.default.isExecutableFile).map(Docker.init)
    }

    func list() async -> DockerState {
        let r = await run(["ps", "-a", "--format", "{{json .}}"], timeout: 10)
        guard r.code == 0 else { return .stopped }
        let items = r.output.split(separator: "\n").compactMap {
            try? JSONDecoder().decode(Container.self, from: Data($0.utf8))
        }
        return .ready(items.sorted { ($0.running ? 0 : 1, $0.name) < ($1.running ? 0 : 1, $1.name) })
    }

    /// action: start, stop, restart. Повертає текст помилки або nil.
    func act(_ action: String, _ id: String) async -> String? {
        let r = await run([action, id], timeout: 40)
        return r.code == 0 ? nil : (r.output.split(separator: "\n").last.map(String.init) ?? "Docker не відповів")
    }

    private func run(_ args: [String], timeout: Double) async -> (code: Int32, output: String) {
        await withCheckedContinuation { done in
            DispatchQueue.global().async {
                let p = Process(), pipe = Pipe()
                p.executableURL = URL(fileURLWithPath: path) // без shell: аргументи не виконуються як команди
                p.arguments = args
                p.standardOutput = pipe
                p.standardError = pipe
                p.standardInput = FileHandle.nullDevice
                do { try p.run() } catch { return done.resume(returning: (-1, error.localizedDescription)) }
                let killer = DispatchWorkItem { p.terminate() }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                killer.cancel()
                done.resume(returning: (p.terminationStatus, String(decoding: data, as: UTF8.self)))
            }
        }
    }
}
