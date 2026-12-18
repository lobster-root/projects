import SwiftUI
import AppKit
import ServiceManagement
import WidgetKit

/// Живі дані: оновлюються кожні 2 секунди.
@MainActor final class LiveModel: ObservableObject {
    @Published var cpu: CPULoad?
    @Published var memory = MemoryUsage.now()
    @Published var disk = DiskUsage.now()
    private var last = CPUTicks.now()

    func run() async {
        WidgetCenter.shared.reloadAllTimelines()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            let now = CPUTicks.now()
            if let last, let now { cpu = CPUTicks.load(from: last, to: now) }
            last = now
            memory = MemoryUsage.now()
            disk = DiskUsage.now()
        }
    }
}

enum Corner: String, CaseIterable {
    case topLeft = "Зліва вгорі", topRight = "Справа вгорі"
    case bottomLeft = "Зліва внизу", bottomRight = "Справа внизу"

    func origin(for size: CGSize, in area: CGRect) -> CGPoint {
        let margin: CGFloat = 16
        let left = self == .topLeft || self == .bottomLeft
        let top = self == .topLeft || self == .topRight
        return CGPoint(x: left ? area.minX + margin : area.maxX - size.width - margin,
                       y: top ? area.maxY - size.height - margin : area.minY + margin)
    }
}

struct DesktopView: View {
    static let size = CGSize(width: 344, height: 164) // як середній віджет macOS
    @ObservedObject var model: LiveModel
    @AppStorage("corner") private var corner = Corner.topLeft
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    var moved: (Corner) -> Void

    var body: some View {
        HStack(spacing: 12) {
            CPUTile(load: model.cpu, memory: model.memory)
            SSDTile(disk: model.disk)
        }
        .padding(16)
        .frame(width: Self.size.width, height: Self.size.height)
        .modifier(Glass())
        .contentShape(.rect)
        .contextMenu {
            Picker("Розташування", selection: $corner) {
                ForEach(Corner.allCases, id: \.self) { Text($0.rawValue) }
            }
            Toggle("Запускати при вході", isOn: $atLogin)
            Divider()
            Button("Закрити MacLoad") { NSApp.terminate(nil) }
        }
        .onChange(of: corner) { moved(corner) }
        .onChange(of: atLogin) {
            do { try atLogin ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
            catch { NSLog("MacLoad login item: \(error)") }
            let actual = SMAppService.mainApp.status == .enabled
            if actual != atLogin { atLogin = actual }
        }
    }
}

/// Прозоре скло macOS 26; на старіших версіях звичайний напівпрозорий матеріал.
struct Glass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.clear, in: .rect(cornerRadius: 22))
        } else {
            content.background(.ultraThinMaterial, in: .rect(cornerRadius: 22))
        }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = LiveModel()
    private var panel: NSPanel!

    func applicationDidFinishLaunching(_ note: Notification) {
        panel = NSPanel(contentRect: CGRect(origin: .zero, size: DesktopView.size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "MacLoad"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        // Над іконками столу, але під усіма вікнами; на кожному робочому столі, не зсувається в Mission Control.
        panel.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: DesktopView(model: model) { [weak self] in self?.place($0) })
        placeSaved()
        panel.orderFrontRegardless()
        NotificationCenter.default.addObserver(self, selector: #selector(placeSaved),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        Task { await model.run() }
    }

    @objc private func placeSaved() {
        place(UserDefaults.standard.string(forKey: "corner").flatMap(Corner.init) ?? .topLeft)
    }

    private func place(_ corner: Corner) {
        guard let screen = NSScreen.screens.first else { return } // екран із рядком меню
        panel.setFrameOrigin(corner.origin(for: DesktopView.size, in: screen.visibleFrame))
    }
}

@main enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
