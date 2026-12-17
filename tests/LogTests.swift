import Foundation
@main struct LogTests{
    @MainActor static func main()throws{
        let id=UUID(),folder=FileManager.default.temporaryDirectory.appendingPathComponent(id.uuidString)
        let d=UserDefaults(suiteName:id.uuidString)!
        defer {try? FileManager.default.removeItem(at:folder);d.removePersistentDomain(forName:id.uuidString)}
        let log=ActivityLog(directory:folder,defaults:d)
        precondition(!log.enabled)
        log.enabled=true
        log.add(id,"検索","https://example.org/?q=secret APIキー: secret")
        let reopened=ActivityLog(directory:folder,defaults:d)
        precondition(reopened.events.count==1 && !reopened.events[0].detail.contains("secret"))
        reopened.enabled=false;reopened.add(id,"依頼","sk-secret")
        precondition(reopened.events.count==1)
        reopened.clear()
        let last=ActivityLog(directory:folder,defaults:d)
        precondition(last.events.isEmpty && !last.enabled)
        print("Log persistence, redaction, opt-out and deletion OK")
    }
}
