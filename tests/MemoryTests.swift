import Foundation

@main
struct MemoryTests {
    static func main() throws {
        precondition(MemorySample.format(999_000_000) == "999 MB")
        precondition(MemorySample.format(1_230_000_000) == "1.23 GB")
        precondition(MemorySample(piPID: 0, modelPID: getpid()) == nil)
        let children = try (0..<2).map { _ in
            try Process.run(URL(fileURLWithPath: "/bin/sleep"), arguments: ["10"])
        }
        defer { children.forEach { $0.terminate() } }
        let sample = MemorySample(piPID: children[0].processIdentifier, modelPID: children[1].processIdentifier)!
        precondition(sample.app > 0 && sample.model > 0 && sample.pi > 0)
        precondition(sample.total == sample.app + sample.pi + sample.model)
        print(sample.detail)
    }
}
