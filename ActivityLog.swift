import SwiftUI

struct RunEvent: Codable, Identifiable {
    let id:UUID
    let time:Date
    let thread:UUID
    let kind:String
    let detail:String
}
@MainActor final class ActivityLog:ObservableObject {
    private let file:URL
    private let defaults:UserDefaults
    @Published private(set) var events=[RunEvent]()
    @Published private(set) var error=""
    @Published var enabled:Bool {didSet{defaults.set(enabled,forKey:"enableActivityLog")}}
    init(directory:URL,defaults:UserDefaults = .standard){
        self.defaults=defaults
        enabled = defaults.bool(forKey:"enableActivityLog")
        file=directory.appendingPathComponent("activity.json")
        if let data=try? Data(contentsOf:file),let old=try? JSONDecoder().decode([RunEvent].self,from:data){
            events=old
            trim()
            if old.count != events.count {save()}
        }
    }
    static func redact(_ input:String)->String{
        var value=String(input.prefix(1200))
        for pattern in [#"(?i)https?://[^\s]+"#,#"(?i)(?:bearer\s+|(?:api[_-]?key|access[_-]?token|authorization|password|パスワード|トークン|秘密鍵|APIキー)\s*["']?\s*[:=：は]?\s*).*$"#,#"\b(?:sk-|ghp_|github_pat_|xox[baprs]-)[\w-]+"#] {
            value=value.replacingOccurrences(of:pattern,with:"[非表示]",options:.regularExpression)
        }
        return value
    }
    func add(_ thread:UUID,_ kind:String,_ detail:String){
        guard enabled else{return}
        events.append(RunEvent(id:UUID(),time:Date(),thread:thread,kind:kind,detail:Self.redact(detail)))
        trim();save()
    }
    func prune(){let n=events.count;trim();if n != events.count {save()}}
    private func trim(){
        let cutoff=Date().addingTimeInterval(-7*86400)
        events=Array(events.filter{$0.time>=cutoff}.suffix(500))
    }
    func clear(){events=[];save()}
    private func save(){
        do{
            let fm=FileManager.default
            try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            if events.isEmpty {
                if fm.fileExists(atPath:file.path){try fm.removeItem(at:file)}
            }else{
                let temp=file.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
                defer{try? fm.removeItem(at:temp)}
                guard fm.createFile(atPath:temp.path,contents:try JSONEncoder().encode(events),attributes:[.posixPermissions:0o600]),
                      rename(temp.path,file.path)==0 else{throw CocoaError(.fileWriteUnknown)}
            }
            error=""
        }catch{self.error="実行ログの保存または削除に失敗しました。"}
    }
}

struct LogPanel:View{
    @ObservedObject var log:ActivityLog
    @Environment(\.dismiss) var dismiss
    @ViewState private var confirm=false
    @ViewState private var filter=""
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            HStack{
                Text("実行ログ").font(.title2.bold())
                Spacer()
                Toggle("このMacに記録",isOn:$log.enabled).toggleStyle(.switch)
            }
            Text("依頼・検索語・操作・回答の冒頭を最大7日分、直近500件まで保存します。機密情報を扱う前に記録をオフにしてください。").foregroundStyle(.secondary)
            TextField("ログを検索",text:$filter)
            if !log.error.isEmpty {Text(log.error).foregroundStyle(.red)}
            List(log.events.reversed().filter{filter.isEmpty || ($0.kind+$0.detail).localizedCaseInsensitiveContains(filter)}){e in
                VStack(alignment:.leading,spacing:4){
                    HStack{
                        Text(e.kind).fontWeight(.medium)
                        Spacer()
                        Text(String(e.thread.uuidString.prefix(6))).monospaced()
                        Text(e.time.formatted(date:.abbreviated,time:.standard))
                    }.font(.caption).foregroundStyle(.secondary)
                    Text(verbatim:e.detail).textSelection(.enabled)
                }.padding(.vertical,4)
            }
            HStack{
                Button("すべて削除",role:.destructive){confirm=true}.disabled(log.events.isEmpty && log.error.isEmpty)
                Spacer()
                Button("閉じる"){dismiss()}.keyboardShortcut(.cancelAction)
            }
        }.padding(20).frame(width:610,height:480).onAppear{log.prune()}
        .alert("このMacの実行ログをすべて削除しますか？",isPresented:$confirm){
            Button("キャンセル",role:.cancel){}
            Button("削除",role:.destructive){log.clear()}
        }
    }
}
