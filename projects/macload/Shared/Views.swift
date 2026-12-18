import SwiftUI
import WidgetKit

enum Format {
    static func percent(_ v: Double?) -> String { v.map { "\(Int(($0 * 100).rounded()))%" } ?? "—" }
    static func cores(_ v: Double) -> String {
        v.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "uk_UA")))
    }
    /// Для RAM гігабайт = 1024³, як у системі.
    static func memory(_ m: MemoryUsage) -> String {
        let gb = { (v: UInt64) in Double(v) / 1_073_741_824 }
        return "RAM \(cores(gb(m.used))) з \(Int(gb(m.total).rounded())) ГБ"
    }
    static func bytes(_ v: Int64) -> String {
        v.formatted(.byteCount(style: .file).locale(Locale(identifier: "uk_UA")))
    }
}

/// Кільце з відсотком: звичайний колір, помаранчевий від warn, червоний від critical.
struct Ring: View {
    var value: Double?
    var tint: Color
    var warn: Double
    var critical: Double

    private var color: Color {
        guard let value else { return .secondary }
        return value >= critical ? .red : value >= warn ? .orange : tint
    }

    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.12), lineWidth: 9)
            Circle().trim(from: 0, to: min(max(value ?? 0, 0), 1))
                .stroke(color, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
            Text(Format.percent(value))
                .font(.system(size: 21, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.7)
                .lineLimit(1)
                .padding(.horizontal, 8)
        }
        .padding(4.5)
    }
}

struct Tile: View {
    var title: String, icon: String, lines: [String]
    var ring: Ring

    var body: some View {
        VStack(spacing: 6) {
            Label(title, systemImage: icon).font(.system(size: 12, weight: .semibold))
            ring.aspectRatio(1, contentMode: .fit)
            VStack(spacing: 1) {
                ForEach(lines, id: \.self) { Text($0).lineLimit(1).minimumScaleFactor(0.75) }
            }
            .font(.system(size: 11)).monospacedDigit().foregroundStyle(.primary.opacity(0.8))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

struct CPUTile: View {
    var load: CPULoad?
    var memory: MemoryUsage?
    var time: String? = nil // час заміру, якщо дані не наживо
    var body: some View {
        Tile(title: time.map { "CPU · \($0)" } ?? "CPU", icon: "cpu",
             lines: [load.map { "Ядра \(Format.cores($0.busyCores)) з \(CPULoad.cores)" } ?? "Немає даних",
                     memory.map(Format.memory)].compactMap { $0 },
             ring: Ring(value: load?.total, tint: .blue, warn: 0.7, critical: 0.9))
    }
}

struct SSDTile: View {
    var disk: DiskUsage?
    var body: some View {
        Tile(title: "SSD", icon: "internaldrive",
             lines: disk.map { ["Зайнято \(Format.bytes($0.used))", "Вільно \(Format.bytes($0.free))"] } ?? ["Немає даних"],
             ring: Ring(value: disk?.fraction, tint: .green, warn: 0.8, critical: 0.9))
    }
}
