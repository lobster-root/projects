import SwiftUI
import WidgetKit

struct LoadEntry: TimelineEntry {
    var date: Date
    var cpu: CPULoad?
    var memory: MemoryUsage?
    var disk: DiskUsage?
    var time: String { date.formatted(.dateTime.hour().minute().locale(Locale(identifier: "uk_UA"))) }
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> LoadEntry {
        LoadEntry(date: .now, cpu: CPULoad(user: 0.2, system: 0.05),
                  memory: MemoryUsage(total: 16 << 30, used: 8 << 30), disk: DiskUsage(total: 1_000_000_000_000, free: 600_000_000_000))
    }
    func getSnapshot(in context: Context, completion: @escaping (LoadEntry) -> Void) { completion(read()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<LoadEntry>) -> Void) {
        let entry = read()
        // Просимо оновлення кожні 5 хв; точний час обирає macOS.
        completion(Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(5 * 60))))
    }
    private func read() -> LoadEntry {
        let cpu = WidgetCPU.read()
        return LoadEntry(date: .now, cpu: cpu, memory: MemoryUsage.now(), disk: DiskUsage.now())
    }
}

struct CPUWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "cpu", provider: Provider()) { e in
            CPUTile(load: e.cpu, memory: e.memory, time: e.time).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("CPU").description("Завантаженість процесора").supportedFamilies([.systemSmall])
    }
}

struct SSDWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ssd", provider: Provider()) { e in
            SSDTile(disk: e.disk).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("SSD").description("Заповненість диска").supportedFamilies([.systemSmall])
    }
}

struct BothWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "both", provider: Provider()) { e in
            HStack(spacing: 12) { CPUTile(load: e.cpu, memory: e.memory, time: e.time); SSDTile(disk: e.disk) }
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("CPU і SSD").description("Процесор і диск разом").supportedFamilies([.systemMedium])
    }
}

@main struct LoadWidgets: WidgetBundle {
    var body: some Widget { CPUWidget(); SSDWidget(); BothWidget() }
}
