import SwiftUI

struct ThreadState: Identifiable {
    var id:UUID
    var lines:[Line]
    var draft:String
    var folder:URL?
    var limit:String?
    var profile=AgentProfile()
    var title:String { if profile.transform=="mask" {return profile.name ?? "マスク"};return String((lines.first?.message ?? (draft.isEmpty ? (profile.name ?? "新しい会話"):draft)).prefix(60)).replacingOccurrences(of:"\n",with:" ") }
}

extension Session {
    var current:ThreadState {ThreadState(id:threadID,lines:lines,draft:draft,folder:folder,limit:limitMessage,profile:profile)}
    func switchTo(_ target:ThreadState){
        guard !busy,target.id != threadID else{return}
        recent.removeAll{$0.id==target.id}
        if !lines.isEmpty || !draft.isEmpty || profile.configured {recent.insert(current,at:0)}
        panel="";mode="";browser=Browser();observeBrowser();artifact="";activeMode=""
        threadID=target.id;lines=target.lines;draft=target.draft
        folder=target.folder;limitMessage=target.limit;profile=target.profile
    }
    func newChat(in location:URL?=nil,keepDraft:Bool=false){
        let input=keepDraft ? draft:""
        if keepDraft {draft=""}
        switchTo(ThreadState(id:UUID(),lines:[],draft:input,folder:location,limit:nil))
    }
    func startAgent(_ agent:SavedAgent){
        guard !busy else{return}
        if lines.isEmpty && draft.isEmpty && profile.name != nil {profile=AgentProfile()}
        newChat()
        profile=agent.profile
        profile.name=agent.name
    }
    func settingsPage(_ index:Int){
        settingsTab=index
        showSettings=true
    }
}

struct Workspace:View {
    @ObservedObject var s:Session
    let accent=Color(red:0.05,green:0.47,blue:0.41)
    @ObservedObject var library:AgentLibrary
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            HStack(spacing:9){
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:32,height:32)
                Text("Alocal").font(.system(size:18,weight:.semibold))
            }
            Button{ s.newChat() }label:{
                Label("新しい会話",systemImage:"square.and.pencil").frame(maxWidth:.infinity,alignment:.leading).padding(10)
                    .background(accent.opacity(0.14),in:RoundedRectangle(cornerRadius:9)).foregroundStyle(.primary)
            }.disabled(s.busy)
            Button{s.showLibrary=true}label:{
                Label("エージェント",systemImage:"person.2").frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,9).contentShape(Rectangle())
            }.disabled(s.busy)
            ScrollView{
                VStack(alignment:.leading,spacing:4) {
                    ForEach(library.items.prefix(4)){agent in
                        Button{s.startAgent(agent)}label:{
                            Label{Text(verbatim:agent.name).lineLimit(1)}icon:{Image(systemName:agent.icon).frame(width:16).foregroundStyle(accent)}
                                .frame(maxWidth:.infinity,alignment:.leading).padding(8).contentShape(Rectangle())
                                .background(s.profile.name==agent.name ? accent.opacity(0.1):Color.clear,in:RoundedRectangle(cornerRadius:8))
                        }.disabled(s.busy).help(agent.name)
                    }
                    if library.items.count>4 {Button("すべて表示"){s.showLibrary=true}.foregroundStyle(accent).padding(8).disabled(s.busy)}
                    Text("最近の会話").font(.caption).foregroundStyle(.secondary).padding(.top,16).padding(.leading,9)
                    if s.lines.isEmpty && s.recent.isEmpty {Text("まだ会話はありません").foregroundStyle(.tertiary).padding(9)}
                    ForEach((s.lines.isEmpty ? []:[s.current])+s.recent) { thread in
                        let selected=thread.id==s.threadID
                        Button{s.switchTo(thread)}label:{
                            HStack(spacing:7) {
                                Image(systemName:thread.folder==nil ? "bubble.left":"folder")
                                    .frame(width:16).foregroundStyle(selected ? accent:Color.secondary)
                                VStack(alignment:.leading,spacing:2){
                                    if let name=thread.profile.name,thread.profile.transform != "mask",!thread.lines.isEmpty {Text(verbatim:name).font(.caption).foregroundStyle(accent).lineLimit(1)}
                                    Text(verbatim:thread.title).lineLimit(1).truncationMode(.tail)
                                }
                                Spacer(minLength:0)
                            }.padding(9).contentShape(Rectangle())
                                .background(selected ? accent.opacity(0.13):Color.clear,in:RoundedRectangle(cornerRadius:8))
                        }.disabled(s.busy).help(thread.title)
                    }
                }
            }
            Button{s.showLog=true}label:{Label("実行ログ",systemImage:"clock.arrow.circlepath")}
            Text("会話は終了時に閉じます").font(.caption).foregroundStyle(.secondary)
            Divider()
            Button{s.settingsPage(1)}label:{Label("ツール・連携",systemImage:"puzzlepiece.extension").frame(maxWidth:.infinity,alignment:.leading)}
                .disabled(s.busy)
            Button{s.settingsPage(0)}label:{Label("設定",systemImage:"gearshape").frame(maxWidth:.infinity,alignment:.leading)}
                .disabled(s.busy)
        }.buttonStyle(.plain).padding(14).frame(width:230).background(.bar)
    }
}

struct ConversationLine:View {
    let line:Line
    let accent:Color
    let s:Session
    @ViewState private var expanded=false
    @ViewState private var showSources=false
    var body:some View{
        if line.who=="操作" {
            DisclosureGroup(isExpanded:$expanded) {
                VStack(alignment:.leading,spacing:5){
                    ForEach(line.actions.indices,id:\.self){i in
                        Text(verbatim:"·  "+line.actions[i])
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.top,4)
            } label:{
                Label(line.actions.count==1 ? (line.actions.first ?? "操作") : "操作履歴（\(line.actions.count)件）", systemImage:"wrench.and.screwdriver")
            }.font(.callout).foregroundStyle(.secondary)
        } else if line.who=="検索結果" {
            VStack(alignment:.leading,spacing:10){
                ForEach(line.references.indices,id:\.self){i in
                    let item=line.references[i]
                    Button{s.openTarget(item.url)}label:{Text(verbatim:"[\(i+1)] "+item.title).multilineTextAlignment(.leading)}.buttonStyle(.link).help(item.url)
                }
            }
        } else if line.who=="あなた" {
            HStack {
                Spacer(minLength:36)
                Text(verbatim:line.message).textSelection(.enabled).font(.system(size:15)).lineSpacing(4)
                    .fixedSize(horizontal:false,vertical:true).padding(.horizontal,15).padding(.vertical,11)
                    .background(accent.opacity(0.1),in:RoundedRectangle(cornerRadius:16))
                    .contextMenu {Button("コピー"){copy()}}
            }
        } else {
            VStack(alignment:.leading,spacing:0){
                if line.who=="Pi" {
                    if s.profile.transform != nil {
                        Text(verbatim:line.message).font(.system(size:15)).lineSpacing(5).textSelection(.enabled)
                            .fixedSize(horizontal:false,vertical:true)
                    } else {
                        MarkdownAnswer(source:line.message).equatable()
                    }
                    if !line.references.isEmpty {
                        DisclosureGroup("出典（"+String(line.references.count)+"件）",isExpanded:$showSources){
                            VStack(alignment:.leading,spacing:8){
                                ForEach(line.references.indices,id:\.self){i in
                                    let ref=line.references[i]
                                    Button{s.browse(ref.url)}label:{Text(verbatim:"[\(i+1)] "+ref.title).lineLimit(2)}
                                        .buttonStyle(.link).help(ref.url)
                                }
                            }.frame(maxWidth:.infinity,alignment:.leading).padding(.top,6)
                        }.padding(.top,10).font(.callout)
                    }
                } else {
                    Label(line.who,systemImage:"info.circle").font(.callout).foregroundStyle(.secondary)
                    Text(verbatim:line.message).textSelection(.enabled).padding(.top,6)
                }
                HStack(spacing:14) {
                    Button{copy()}label:{Label("コピー",systemImage:"doc.on.doc")}.help("全文をコピー")
                    if line.who=="Pi" && s.profile.transform==nil {
                        Button{s.preview(line.message)}label:{Label("プレビュー",systemImage:"rectangle.split.2x1")}.disabled(s.busy)
                    }
                }.buttonStyle(.plain).font(.callout).foregroundStyle(.secondary).padding(.top,10)
            }
        }
    }
    func copy(){
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(line.message,forType:.string)
    }
}

struct AgentProfile:Codable,Equatable {
    var enabled=false
    var prompt=""
    var steps=""
    var count:Int {steps.split(whereSeparator:{$0.isNewline}).filter{!$0.trimmingCharacters(in:.whitespaces).isEmpty}.count}
    var name:String?
    var transform:String?
    var configured:Bool {name != nil || enabled || !prompt.isEmpty || count>0}
}

struct ProfileFields:View {
    @Binding var value:AgentProfile
    var body:some View {
        Group {
            if value.transform==nil {
            HStack{
                Toggle("自律実行",isOn:$value.enabled).toggleStyle(.switch)
                Spacer()
                Menu("例を挿入"){
                    Button("Mac の環境を調査"){
                        value=AgentProfile(enabled:true,prompt:"Macの調査担当です。コマンドの実測結果を日本語で簡潔に報告してください。",steps:"terminalで sw_vers を実行し、OSを確認する。\nterminalで uname -m を実行し、OSとCPUアーキテクチャを報告する。")
                    }
                    Button("文章の校正"){value=AgentProfile(enabled:true,prompt:"日本語の編集者です。意図や事実を変えずに読みやすく整えます。",steps:"曖昧な表現と誤字を確認し、修正案を作る。\n元の文と比較し、意味を変えていないことを確認して修正文だけを返す。")}
                }.fixedSize()
            }
            }
            Text("システムプロンプト").bold()
            Text(value.transform==nil ? "共通設定に加えて、役割・目的・回答形式を指示できます。自律実行がオフでも適用されます。":"毎回の原文をこの指示だけで変換します。外部ツールは使いません。").foregroundStyle(.secondary)
            TextEditor(text:$value.prompt).font(.body).padding(6).frame(height:108)
                .overlay(RoundedRectangle(cornerRadius:8).stroke(.quaternary)).accessibilityLabel("システムプロンプト")
            if value.transform==nil {
            HStack{
                Text("実行手順").bold()
                Spacer()
                Text("1行に1手順 · "+String(value.count)+" / 5").foregroundStyle(value.count>5 ? Color.red:Color.secondary)
            }
            TextEditor(text:$value.steps).font(.body).padding(6).frame(height:86)
                .overlay(RoundedRectangle(cornerRadius:8).stroke(.quaternary)).accessibilityLabel("実行手順")
            Text("自律実行中は通常チャットの送信ごとに上から順に実行します。手順が空なら Pi が進め方を判断します。ツールは既存の確認設定に従い、最大8回まで使います。").font(.callout).foregroundStyle(.secondary)
            }
            if value.invalid {Text("プロンプトは3,000文字以内、手順は合計1,000文字以内で5行までです。").foregroundStyle(.red)}
        }
    }
}
extension AgentProfile {
    var invalid:Bool {count>5 || prompt.count>3000 || steps.count>1000}
}

struct AgentSheet:View {
    @ObservedObject var s:Session
    @ViewState var value:AgentProfile
    @Environment(\.dismiss) var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            Text("この会話の指示").font(.title2.bold())
            if let name=value.name {Text("「"+name+"」の変更はこの会話にだけ反映されます。").foregroundStyle(.secondary)}
            ProfileFields(value:$value)
            HStack{
                Button("解除"){value=AgentProfile()}
                Spacer()
                Button("キャンセル"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("適用"){s.profile=value;dismiss()}.buttonStyle(.borderedProminent).disabled(value.invalid)
            }
        }.padding(22).frame(width:570)
    }
}
