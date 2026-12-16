import Foundation

@main
struct UpdateTests {
    static func main() async throws {
        let manifest = try Data(contentsOf:URL(fileURLWithPath:".build/Alocal-update.json"))
        let release = try Release.verified(manifest)
        var changed = try JSONDecoder().decode([String:String].self,from:manifest)
        changed["version"] = "999.1.2"
        precondition((try? Release.verified(JSONEncoder().encode(changed))) == nil)
        precondition(release.newer(than:"0.0.0") && !release.newer(than:release.version) && !release.newer(than:"999.0.0"))
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? fm.removeItem(at:root)}
        let target = root.appendingPathComponent("Alocal.app")
        let contents = target.appendingPathComponent("Contents")
        try fm.createDirectory(at:contents,withIntermediateDirectories:true)
        let old = ["CFBundleIdentifier":"io.github.hirykawa.Alocal","CFBundleShortVersionString":"0.0.1"]
        try PropertyListEncoder().encode(old).write(to:contents.appendingPathComponent("Info.plist"))
        do {
            try release.install(contents.appendingPathComponent("Info.plist"),over:target)
            fatalError("accepted incorrect digest")
        } catch Release.Failure.invalid {}
        let original = try Release.info(target)
        precondition(original["CFBundleShortVersionString"] as? String == "0.0.1")
        let zip:URL
        if CommandLine.arguments.contains("--live") {
            let latest = try await Release.latest()
            precondition(latest.version == release.version)
            zip = try await latest.download()
        } else {
            zip = URL(fileURLWithPath:".build/Alocal-\(release.version)-macOS-arm64.zip")
        }
        try release.install(zip,over:target)
        let updated = try Release.info(target)
        precondition(updated["CFBundleShortVersionString"] as? String == release.version)
        print("Verified signature, version, tampering rejection and installation of",release.version)
    }
}
