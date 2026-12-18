import SwiftUI
// Перевіряє підрахунок і малює віджети у PNG.
func t(_ u: UInt32, _ s: UInt32, _ i: UInt32) -> CPUTicks { CPUTicks(user: u, system: s, idle: i, nice: 0) }
precondition(CPUTicks.load(from: t(0,0,0), to: t(20,10,70)) == CPULoad(user: 0.2, system: 0.1))
precondition(CPUTicks.load(from: t(50,50,50), to: t(1,1,1)) == nil)
precondition(CPUTicks.load(from: t(5,5,5), to: t(5,5,5)) == nil)
let a = CPUTicks.now()!; sleep(2); let b = CPUTicks.now()!
let mem = MemoryUsage.now()!
precondition(mem.used > 0 && mem.used < mem.total)
print(Format.memory(mem))
let cpu = CPUTicks.load(from: a, to: b)!, disk = DiskUsage.now()!
print("cpu", cpu, "disk", Format.percent(disk.fraction), "free", Format.bytes(disk.free), "total", Format.bytes(disk.total))
MainActor.assumeIsolated {
    func both(_ c: CPULoad?, _ d: DiskUsage?) -> some View {
        HStack(spacing: 12) { CPUTile(load: c, memory: mem, time: "16:40"); SSDTile(disk: d) }
            .padding(16).frame(width: 344, height: 164).background(.background, in: .rect(cornerRadius: 22))
    }
    func sheet(_ s: ColorScheme) -> some View {
        VStack(spacing: 12) {
            CPUTile(load: CPULoad(user: 0.88, system: 0.12), memory: mem, time: "16:40")
                .padding(16).frame(width: 164, height: 164).background(.background, in: .rect(cornerRadius: 22))
            both(cpu, disk); both(CPULoad(user: 0.88, system: 0.12), DiskUsage(total: 994_000_000_000, free: 100_000_000_000)); both(nil, nil) }
            .padding(16).background(.gray).environment(\.colorScheme, s)
    }
    let r = ImageRenderer(content: HStack(spacing: 0) { sheet(.light); sheet(.dark) }); r.scale = 2
    let rep = NSBitmapImageRep(cgImage: r.cgImage!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
