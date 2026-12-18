import SwiftUI
// Малює панель у PNG: preview файл.png -sites '("example.com")' -repos '("cli/cli")'
@main enum Preview {
    @MainActor static func main() async {
        _ = NSApplication.shared
        let store = Store()
        try? await Task.sleep(for: .seconds(9))
        store.message = nil
        let host = NSHostingView(rootView: Panel(store: store).background(Color(nsColor: .windowBackgroundColor)))
        host.appearance = NSAppearance(named: .darkAqua)
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let w = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.contentView = host // вікно не показуємо
        host.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .seconds(1))
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
        print("problems", store.problems)
    }
}
