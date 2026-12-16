import SwiftUI

struct MemorySample {
    let app, pi, model: UInt64
    var total: UInt64 { app + pi + model }

    static func footprint(_ pid: pid_t) -> UInt64? {
        guard pid > 0 else { return nil }
        var info = rusage_info_v2()
        let status = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
            }
        }
        return status == 0 ? info.ri_phys_footprint : nil
    }

    init?(piPID: pid_t, modelPID: pid_t) {
        guard let a = Self.footprint(getpid()), let p = Self.footprint(piPID),
              let m = Self.footprint(modelPID) else { return nil }
        app = a
        pi = p
        model = m
    }

    static func format(_ bytes: UInt64) -> String {
        bytes >= 1_000_000_000
            ? String(format: "%.2f GB", Double(bytes) / 1e9)
            : String(format: "%.0f MB", Double(bytes) / 1e6)
    }

    var detail: String {
        "メモリ使用量（1秒ごとに更新）\nAlocal  \(Self.format(app))\nPi  \(Self.format(pi))\nモデル推論  \(Self.format(model))"
    }
}

private typealias MemoryState<T> = SwiftUI.State<T>

struct MemoryIndicator: View {
    let piPID, modelPID: pid_t
    @MemoryState private var sample: MemorySample?
    private static let ticks = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        let value = sample.map { MemorySample.format($0.total) } ?? "—"
        HStack(spacing: 5) {
            Image(systemName: "memorychip")
            Text(value).monospacedDigit()
        }
        .font(.callout).foregroundStyle(.secondary).fixedSize()
        .help(sample?.detail ?? "メモリ使用量を取得できません")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("メモリ使用量")
        .accessibilityValue(value)
        .onAppear { refresh() }
        .onReceive(Self.ticks) { _ in refresh() }
    }

    private func refresh() {
        sample = MemorySample(piPID: piPID, modelPID: modelPID)
    }
}
