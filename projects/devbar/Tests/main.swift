import Foundation
func eq<T: Equatable>(_ a: T, _ b: T, _ line: Int = #line) {
    guard a == b else { print("ПОМИЛКА, рядок \(line): \(a) != \(b)"); exit(1) }
}
eq(Target.parse("site.com"), .web(URL(string: "https://site.com")!))
eq(Target.parse(" site.com/a/b "), .web(URL(string: "https://site.com/a/b")!))
eq(Target.parse("http://localhost:3000"), .web(URL(string: "http://localhost:3000")!))
eq(Target.parse("10.0.0.5:22"), .tcp(host: "10.0.0.5", port: 22))
eq(Target.parse("a.com:99999"), nil)
eq(Target.parse("apple/swift"), .repo("apple/swift"))
eq(Target.parse("https://github.com/apple/swift.git"), .repo("apple/swift"))
eq(Target.parse("https://github.com/apple/swift/actions"), .repo("apple/swift"))
for bad in ["", "hello", "file:///etc/passwd", "a b.com", "https://"] { eq(Target.parse(bad), nil) }

func run(_ s: String, _ c: String) -> Data {
    Data(#"{"workflow_runs":[{"name":"CI","status":"\#(s)","conclusion":\#(c),"head_branch":"main","html_url":"https://github.com/a/b/actions/runs/1"}]}"#.utf8)
}
eq(try GitHub.decode(run("completed", "\"success\"")).state, .ok)
eq(try GitHub.decode(run("completed", "\"failure\"")).state, .failed)
eq(try GitHub.decode(run("in_progress", "null")).state, .running)
eq(try GitHub.decode(run("completed", "\"success\"")).title, "CI · main")
eq(try GitHub.decode(Data(#"{"workflow_runs":[]}"#.utf8)).url, nil)

// Несправжній docker: перевіряємо розбір списку, дії та помилки.
let fake = Docker(path: CommandLine.arguments[1])
guard case .ready(let list) = await fake.list() else { print("ПОМИЛКА: docker"); exit(1) }
eq(list.map(\.name), ["api", "web", "db"])
eq(list.map(\.broken), [true, false, false])
eq(await fake.act("restart", "a1"), nil)
eq(await fake.act("stop", "bad"), "No such container: bad")
eq(await Docker(path: "/nope").list(), .stopped)
print("Логіка: усе гаразд")

if CommandLine.arguments.contains("--net") {
    for s in ["example.com", "github.com:22", "example.com/немає", "no-such-host.invalid", "http://127.0.0.1:9", "127.0.0.1:9", "https://expired.badssl.com"] {
        if let t = Target.parse(s) { print(s, await Checker.once(t)) } else { print(s, "не розпізнано") }
    }
    print("cli/cli", await GitHub.latest("cli/cli"))
    print("nope", await GitHub.latest("cli/no-such-repo-xyz"))
}
