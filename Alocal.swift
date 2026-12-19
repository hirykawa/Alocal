import SwiftUI
import CryptoKit
import AppKit
import WebKit

let resources = Bundle.main.resourceURL!
let storage = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Alocal")
let weights = storage.appendingPathComponent("LFM3-1.7B-QAD-Q4_0.gguf")
let pupsFile=storage.appendingPathComponent("Pack-of-Pups-0fd0bfd5-Q4-v1.gguf")
let source = URL(string:"https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF/resolve/cd0c74c575b5c416f3011b5b4c298077f26ca8c2/LFM3-1.7B-QAD-Q4_0.gguf")!
let digest = "43a7d09a0e9cba91b63eb7052488b9564569bddfd65754d2e426465e572a7452"
func verify(_ url: URL) -> Bool {
    guard let f = try? FileHandle(forReadingFrom:url) else {return false}
    defer {try? f.close()}
    var hash = SHA256()
    while let data = try? f.read(upToCount: 1048576), !data.isEmpty { hash.update(data:data) }
    return hash.finalize().map {String(format:"%02x",$0)}.joined()==digest
}
struct Line:Identifiable {
    let id=UUID()
    let who:String
    var message:String
    var actions=[String]()
    var references=[WebSource]()
}
final class Delegate:NSObject,NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {true}
}
@MainActor final class Session:ObservableObject {
    @Published var phase="setup"
    @Published var status="初回設定"
    @Published var draft=""
    @Published var lines=[Line]()
    @Published var folder:URL?
    @Published var busy=false
    @Published var stage="入力を処理中"
    @Published var limitMessage:String?
    @Published var sidebar=true
    @Published var licensePage:LicensePage?
    @Published var mode=""
    @Published var panel=""
    @Published var browser=Browser()
    @Published var artifact=""
    @Published var format="md"
    let log=ActivityLog(directory:storage.appendingPathComponent("Logs"))
    @Published var profile=AgentProfile()
    @Published var showAgent=false
    @Published var showLibrary=false
    let library=AgentLibrary()
    @Published var showLog=false
    var planning:(String,URL?)?
    var plannedAction:BrowserIntent?
    var reading:Task<Void,Never>?
    var browserJob:Task<Void,Never>?
    var pendingButton:(URL,String)?
    var afterSearch:(Int,Bool)?
    var sources=[WebSource]()
    var activeMode=""
    @Published var recent=[ThreadState]()
    @Published var threadID=UUID()
    var settingsTab=0
    @Published var progress=0.0
    @Published var settings=Preferences.load()
    @Published var showSettings=false
    @Published var discovering=false
    @Published var available=[RemoteTool]()
    @Published var discoveryError=""
    @Published var approval:String?
    @Published var modelPID:pid_t = 0
    @Published var modelName="LFM3-1.7B"
    @Published var switching=false
    @Published var modelError=""
    func selectModel(_ name:String){
        guard phase=="ready",!busy,name != modelName else{return}
        busy=true;switching=true;stage="モデルを準備中";status="切替中"
        send(["action":"model","model":name])
    }
    var process: Process?
    var input: FileHandle?
    var download: URLSessionDownloadTask?
    var buffer=Data()
    var tried=false

    func observeBrowser(){
        browser.record={ [weak self] kind,detail in
            guard let self else{return}
            self.log.add(self.threadID,kind,detail)
        }
    }
    func start() {
        observeBrowser()
        guard !tried else{return}
        tried=true
        if FileManager.default.fileExists(atPath:weights.path){prepare(weights)}
    }
    func failure(_ s:String){discovering=false;approval=nil;status=s;phase="failed";busy=false}
    func prepare(_ url:URL) {
        phase="check";status="モデルを検証中"
        Task {
            let valid=await Task.detached {verify(url)}.value
            if !valid {
                if url != weights {try? FileManager.default.removeItem(at:url)}
                failure("モデルを検証できません。再ダウンロードしてください。");return
            }
            do {
                if url != weights {
                    if FileManager.default.fileExists(atPath:weights.path){
                        _ = try FileManager.default.replaceItemAt(weights,withItemAt:url)
                    }else{try FileManager.default.moveItem(at:url,to:weights)}
                }
                try launch()
            }catch{failure(error.localizedDescription)}
        }
    }
    func fetch(){
        do{try FileManager.default.createDirectory(at:storage,withIntermediateDirectories:true)}
        catch{failure(error.localizedDescription);return}
        phase="fetch";status="モデルをダウンロード中";progress=0
        let tmp=storage.appendingPathComponent(UUID().uuidString+".part")
        let task=URLSession.shared.downloadTask(with:source){file,response,error in
            do {
                guard let file, (response as? HTTPURLResponse)?.statusCode==200 else {throw error ?? URLError(.badServerResponse)}
                try FileManager.default.moveItem(at:file,to:tmp)
                Task { @MainActor in self.prepare(tmp) }
            }catch{Task { @MainActor in self.failure(error.localizedDescription) }}
        }
        download=task;task.resume()
        Task {
            while phase=="fetch" {
                progress=min(1,Double(task.countOfBytesReceived)/1049615680)
                try? await Task.sleep(nanoseconds:200_000_000)
            }
        }
    }
    func launch() throws {
        phase="starting";status="LFM3 を起動中";buffer.removeAll()
        let p=Process(),i=Pipe(),o=Pipe()
        let bin=Bundle.main.executableURL!.deletingLastPathComponent()
        p.executableURL=bin.appendingPathComponent("node")
        p.arguments=[resources.appendingPathComponent("agent.mjs").path,bin.appendingPathComponent("llama-server").path,weights.path]
        if UserDefaults.standard.string(forKey:"preferredModel")=="Pack-of-Pups" && FileManager.default.fileExists(atPath:pupsFile.path){
            p.arguments?.append("--pups")
        }
        p.currentDirectoryURL=storage
        p.environment=["PATH":"/usr/bin:/bin","HOME":NSHomeDirectory(),"LANG":"en_US.UTF-8"]
        p.standardInput=i;p.standardOutput=o;p.standardError=FileHandle.nullDevice
        process=p;input=i.fileHandleForWriting
        try p.run()
        let read=o.fileHandleForReading
        DispatchQueue.global().async {
            while true {
                let chunk=read.availableData
                if chunk.isEmpty {break}
                DispatchQueue.main.async {if self.process === p {self.receive(chunk)}}
            }
            DispatchQueue.main.async {
                if self.process === p && self.phase != "failed" {self.failure("Pi が終了しました。もう一度起動してください。")}
            }
        }
    }
    func receive(_ data:Data) {
        buffer.append(data)
        while let end=buffer.firstIndex(of:10) {
            let raw=buffer.prefix(upTo:end)
            buffer.removeSubrange(...end)
            guard let event=try? JSONDecoder().decode([String:String].self,from:raw),let text=event["text"] else {continue}
            if let type=event["type"],["activity","error","notice","limit","fatal","query"].contains(type){
                log.add(threadID,["query":"検索語","activity":"操作","error":"エラー","notice":"通知","limit":"出力上限","fatal":"起動エラー"][type] ?? type,text)
            }
            switch event["type"] {
            case "modelProgress":
                stage=text
                if phase != "ready" {status=text}
            case "modelError":modelError=text
            case "model":
                modelName=text
                UserDefaults.standard.set(text,forKey:"preferredModel")
            case "ready":
                switching=false;busy=false
                modelPID=pid_t(text) ?? 0;phase="ready";status="ローカル"
            case "browserPlan":
                if let (request,_)=planning,let plan=try? JSONDecoder().decode([String:String].self,from:Data(text.utf8)),let name=plan["name"]{
                    plannedAction=BrowserIntent.planned(name,plan["value"] ?? "",request:request)
                    log.add(threadID,"Pi",name)
                }
            case "browserRead":readForAgent(text)
            case "query":
                browser.lastQuery=text
                browser.results=[];browser.visited=[];browser.candidates=[];browser.followLinks=[]
            case "stage":stage=text
            case "limit":limitMessage=text
            case "notice":lines.append(Line(who:"Alocal",message:text))
            case "sources":sources=(try? JSONDecoder().decode([WebSource].self,from:Data(text.utf8))) ?? []
            case "searchHits":
                browser.results=(try? JSONDecoder().decode([WebSource].self,from:Data(text.utf8))) ?? []
            case "text":
                if lines.last?.who != "Pi" { lines.append(Line(who:"Pi",message:"")) }
                lines[lines.count-1].message+=text
            case "discovery":
                discovering=false
                available=(try? JSONDecoder().decode([RemoteTool].self,from:Data(text.utf8))) ?? []
                if available.isEmpty {discoveryError="登録可能なツールがありません。"}
            case "discoveryError":discovering=false;discoveryError=text
            case "confirm":approval=text
            case "discard":
                if lines.last?.who=="Pi" {lines.removeLast()}
            case "activity":
                if lines.last?.who != "操作" {lines.append(Line(who:"操作",message:""))}
                lines[lines.count-1].actions.append(text)
            case "error":lines.append(Line(who:"エラー",message:text))
            case "fatal":failure(text)
            case "done":
                reading?.cancel();reading=nil
                busy=false;status="ローカル"
                if activeMode=="plan" {activeMode="";applyPlan();continue}
                if activeMode=="navigate" && !sources.isEmpty {
                    let hits=sources
                    lines.append(Line(who:"検索結果",message:"検索結果を選択してください。",references:hits))
                    if let (index,summary)=afterSearch {
                        if hits.indices.contains(index) {openTarget(hits[index].url,summary:summary)}
                        else{report("指定した番号の結果がありません。",failed:true)}
                    }
                }
                afterSearch=nil
                if !sources.isEmpty {log.add(threadID,"参照先",sources.map{$0.title}.joined(separator:" / "))}
                if lines.last?.who=="Pi" {
                    if profile.transform==nil {log.add(threadID,"回答",String(lines.last!.message.prefix(350)))}
                    if !sources.isEmpty {lines[lines.count-1].references=sources}
                    if activeMode=="artifact" && limitMessage==nil {preview(lines.last!.message);mode=""}
                }
                sources=[]
            default:break
            }
        }
    }
    func send(_ body:[String:Any]){
        guard process?.isRunning==true,let input else{return}
        do{try input.write(contentsOf:JSONSerialization.data(withJSONObject:body.merging(["session":threadID.uuidString,"profile":profile.dictionary]){a,_ in a})+Data([10]))}
        catch{failure(error.localizedDescription)}
    }
    func ask(){
        let text=draft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !busy,!text.isEmpty,phase=="ready" else{return}
        if profile.transform != nil {submit(text,mode:"");return}
        if mode != "artifact",let intent=BrowserIntent.parse(text,active:panel=="browser",hasResults:!lastResults.isEmpty){
            if intent == .question,panel=="browser",browser.loaded,
               text.range(of:"押す|押し|選ん|選択|タップ|クリック|進め|戻り|戻し|入力|打って|打ち込|検索|移動|下げて|上げて|飛んで|開きたい|スクロール",options:.regularExpression) != nil {
                planBrowser(text);return
            }
            browserRequest(text,intent);return
        }
        submit(text,mode:mode)
    }
    func submit(_ text:String,mode:String,page:String=""){
        guard !busy,phase=="ready" else{return}
        if let kind=profile.transform {log.add(threadID,"ローカル変換",kind)}
        else {log.add(threadID,mode.isEmpty ? "依頼":"依頼・"+mode,text)}
        if ["navigate","web"].contains(mode){browser.resultPage=nil}
        activeMode=mode;draft="";begin()
        lines.append(Line(who:"あなた",message:text))
        let hits=browser.candidates
        send(["action":"prompt","text":text,"mode":mode,"page":page,
              "candidates":mode=="research" ? hits.map{["url":$0.url,"title":$0.title]}:[],
              "topic":browser.lastQuery,"settings":settings.dictionary,"folder":folder?.path ?? ""])
    }
    func begin(){
        limitMessage=nil;stage="入力を処理中"
        busy=true;status="生成中"
    }
    func resumeAnswer(){
        guard !busy,limitMessage != nil,phase=="ready" else{return}
        begin()
        send(["action":"continue","settings":settings.dictionary,"folder":folder?.path ?? ""])
    }
    func choose(){
        let panel=NSOpenPanel();panel.canChooseDirectories=true;panel.canChooseFiles=false
        panel.prompt="このフォルダで開始"
        panel.message="新しい会話を開始します。ファイルの読み書きは操作ごとに確認します。"
        if panel.runModal() == .OK {newChat(in:panel.url?.resolvingSymlinksInPath(),keepDraft:true)}
    }
    func decide(_ ok:Bool){
        approval=nil
        if let (url,label)=pendingButton {
            pendingButton=nil
            guard ok else{report("操作を取り消しました。");return}
            let b=browser
            Task {
                guard b.page.url==url,let result=try? await b.locate(label,perform:true),result["clicked"] != nil else{
                    report("ボタンを確認できませんでした。",failed:true);return
                }
                report("「"+label+"」を押しました。")
            }
        }else{send(["action":"approve","ok":ok])}
    }
    func close(){download?.cancel();try? input?.close();process?.terminate()}
}
// Run before SwiftUI's multiline field inserts a newline. Leave composition to the input method.
struct ComposerReturn:NSViewRepresentable {
    var focused:Bool
    var send:()->Void
    final class Monitor:NSView {
        var handler:ComposerReturn?
        var token:Any?
        override func viewDidMoveToWindow(){
            super.viewDidMoveToWindow()
            if let token {NSEvent.removeMonitor(token);self.token=nil}
            guard window != nil else{return}
            token=NSEvent.addLocalMonitorForEvents(matching:.keyDown){[weak self] event in
                guard let self,let window=self.window,event.window===window,
                      let handler=self.handler,handler.focused,
                      let editor=window.firstResponder as? NSTextView,
                      self.convert(self.bounds,to:nil).intersects(editor.convert(editor.visibleRect,to:nil))
                else{return event}
                return handler.handle(event,editor:editor)
            }
        }
    }
    func handle(_ event:NSEvent,editor:NSTextView)->NSEvent? {
        guard focused,[36,76].contains(event.keyCode),
              event.modifierFlags.intersection([.control,.command,.option]).isEmpty,
              !editor.hasMarkedText() else{return event}
        if event.modifierFlags.contains(.shift){editor.insertNewlineIgnoringFieldEditor(nil)}
        else if !event.isARepeat {send()}
        return nil
    }
    func makeNSView(context:Context)->Monitor{Monitor()}
    func updateNSView(_ view:Monitor,context:Context){view.handler=self}
}
enum LicensePage:String,Identifiable {
    case app="Alocal",model="LFM",loyal="Loyal"
    var id:String {rawValue}
}

struct LicenseReader:NSViewRepresentable {
    let page:LicensePage
    func makeNSView(context:Context)->WKWebView {
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript=false
        let view=WKWebView(frame:.zero,configuration:config)
        let file=resources.appendingPathComponent("licenses.html")
        var location=URLComponents(url:file,resolvingAgainstBaseURL:true)!
        location.fragment=page.rawValue
        view.loadFileURL(location.url!,allowingReadAccessTo:file)
        return view
    }
    func updateNSView(_ view:WKWebView,context:Context){}
}

struct Content:View {
    let updates:Updates
    @ObservedObject var s:Session
    @FocusState var typing:Bool
    @ViewState private var confirmPups=false
    var modelPicker:some View {
        Menu {
            Button{ s.selectModel("LFM3-1.7B") }label:{
                Label("LFM3-1.7B · 1.05 GB",systemImage:s.modelName=="LFM3-1.7B" ? "checkmark":"bolt")
            }
            Button{
                if FileManager.default.fileExists(atPath:pupsFile.path){s.selectModel("Pack-of-Pups")}
                else{confirmPups=true}
            }label:{
                Label("Loyal Pack of Pups · 35B",systemImage:s.modelName=="Pack-of-Pups" ? "checkmark":"pawprint")
            }
            Divider()
            Button("Pack of Pups のライセンス"){s.licensePage = .loyal}
        }label:{
            Text(s.modelName=="Pack-of-Pups" ? "Pack of Pups":s.modelName).fontWeight(.medium)
        }.menuStyle(.borderlessButton).fixedSize().disabled(s.busy).help("会話を保ったままモデルを切り替えます")
    }
    let accent=Color(red:0.05,green:0.47,blue:0.41)
    var body:some View {
        HStack(spacing:0) {
            if s.sidebar && s.phase=="ready" {Workspace(s:s,library:s.library);Divider()}
            VStack(spacing:0){
            HStack(spacing:10){
                if s.phase=="ready" {
                    Button{if !s.sidebar{s.panel=""};s.sidebar.toggle()}label:{Image(systemName:"sidebar.left")}.help("サイドバー")
                }
                if (!s.sidebar && s.panel.isEmpty) || s.phase != "ready" {Text("Alocal").font(.title3.bold())}
                if s.phase=="ready"{modelPicker}
                if !s.lines.isEmpty {Text(verbatim:s.profile.name ?? s.current.title).fontWeight(.medium).lineLimit(1).truncationMode(.tail)}
                Spacer()
                if s.phase=="ready",let pi=s.process {
                    MemoryIndicator(piPID:pi.processIdentifier,modelPID:s.modelPID)
                    Divider().frame(height:16)
                }
                if s.busy {ProgressView().controlSize(.small)}
                else {Circle().fill(s.phase=="ready" ? accent : Color.secondary).frame(width:7,height:7)}
                Text(s.phase=="failed" ? "エラー":s.status).font(.callout)
                Divider().frame(height:16)
                if !s.sidebar {
                    Button {s.showLog=true} label:{Image(systemName:"clock.arrow.circlepath")}.help("実行ログ")
                }
                Button {s.settingsPage(0)} label:{Image(systemName:"gearshape")}.keyboardShortcut(",",modifiers:.command).help("設定").disabled(s.phase != "ready" || s.busy)
                Button {s.licensePage = .app} label:{Image(systemName:"info.circle")}.help("ライセンス")
                Button {s.newChat();typing=true} label:{Image(systemName:"square.and.pencil")}.disabled(s.phase != "ready" || s.busy).help("新しい会話").keyboardShortcut("n")
            }.buttonStyle(.plain).padding(18)
            UpdateBanner(updates:updates)
            if s.phase=="ready"{chat}else{setup}
            }.frame(minWidth:490)
            if !s.panel.isEmpty {
                Divider()
                Group {
                    if s.panel=="browser" {BrowserPanel(s:s,browser:s.browser)}
                    else {ArtifactPanel(s:s)}
                }.frame(minWidth:355,idealWidth:460,maxWidth:740)
            }
        }.frame(minWidth:!s.panel.isEmpty ? 880:(s.sidebar ? 720:540),minHeight:480).tint(accent)
        .onChange(of:s.threadID){_,_ in typing=true}
        .onAppear{s.start()}.onChange(of:s.phase){_,value in if value=="ready"{typing=true}}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)){_ in s.close()}
        .alert("Loyal Pack of Pups を追加しますか？",isPresented:$confirmPups){
            Button("キャンセル",role:.cancel){}
            Button("ダウンロード"){s.selectModel("Pack-of-Pups")}
        }message:{
            Text("Hugging Face から約16 GBを取得して、このMacでGGUFに変換します。初回は空き容量51 GB、変換後は約32.7 GBを使います。数分以上かかり、LFM3より低速です。Apache License 2.0 が適用されます。")
        }
        .alert("モデルの切り替え",isPresented:Binding(get:{!s.modelError.isEmpty},set:{if !$0{s.modelError=""}})){
            Button("OK"){s.modelError=""}
        }message:{Text(s.modelError)}
        .sheet(item:$s.licensePage){page in
            VStack(spacing:0){
                LicenseReader(page:page)
                Divider()
                HStack{
                    Text("Alocal v"+updates.version).foregroundStyle(.secondary)
                    Spacer()
                    Button("閉じる"){s.licensePage=nil}.keyboardShortcut(.cancelAction)
                }.padding(14)
            }.frame(width:800,height:560)
        }
        .sheet(isPresented:$s.showLibrary){AgentManager(s:s,library:s.library)}
        .sheet(isPresented:$s.showAgent){AgentSheet(s:s,value:s.profile)}
        .sheet(isPresented:$s.showLog){LogPanel(log:s.log)}
        .sheet(isPresented:$s.showSettings){PreferencesView(s:s,value:s.settings,tab:s.settingsTab)}
        .sheet(isPresented:Binding(get:{s.approval != nil},set:{if !$0 && s.approval != nil{s.decide(false)}})){
            VStack(alignment:.leading,spacing:14){
                Text("ツールの実行を許可しますか？").font(.headline)
                ScrollView{Text(s.approval ?? "").font(.body.monospaced()).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)}
                HStack{Spacer();Button("拒否"){s.decide(false)}.keyboardShortcut(.cancelAction);Button("今回だけ許可"){s.decide(true)}}
            }.padding(22).frame(width:520,height:360)
        }
    }
    var setup:some View {
        VStack(spacing:18){
            Spacer()
            Image(systemName:"cpu").font(.system(size:44)).foregroundStyle(accent)
            if s.phase=="setup" || s.phase=="failed" {
                Text(s.phase=="failed" ? s.status:"このMacで Pi を使う").font(.title2.bold())
                Text("LiquidAI の LFM3-1.7B（約1.05 GB）を Hugging Face から取得します。\n取得後はオフラインで使えます。").multilineTextAlignment(.center)
                Text("モデルには LFM Open License v1.0 が適用されます。\n年商1,000万米ドル以上の場合は、商用利用の条件をご確認ください。").font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("モデルの利用条件を読む"){s.licensePage = .model}.buttonStyle(.link)
                HStack{
                    if s.phase=="failed" && FileManager.default.fileExists(atPath:weights.path){Button("起動を再試行"){s.prepare(weights)}}
                    Button("モデルをダウンロード"){s.fetch()}.buttonStyle(.borderedProminent).controlSize(.large)
                }
            } else if s.phase=="fetch"{
                ProgressView(value:s.progress).frame(width:320)
                Text("\(Int(s.progress*100))%").monospacedDigit()
                Button("中止"){s.download?.cancel()}
            } else {ProgressView();Text(s.status)}
            Spacer()
        }.padding(24).frame(maxWidth:.infinity)
    }
    var chat:some View {
        VStack(spacing:0){
            if s.lines.isEmpty {
                Spacer()
                HStack(spacing:12){
                    Image(systemName:"sparkle").foregroundStyle(accent)
                    Text(verbatim:s.profile.name ?? "何をお手伝いしましょうか？")
                        .multilineTextAlignment(.center)
                }.font(.system(size:28,weight:.medium,design:.serif)).padding(.horizontal,20)
                if let kind=s.profile.transform {
                    Text(kind=="mask" ? "共有前に個人情報が残っていないか確認してください。":kind=="slack" ? "投稿用の文章を作成します。Slackへの送信は行いません。":"原文を貼り付けて送信してください。")
                        .foregroundStyle(.secondary).padding(.top,10)
                }
            } else {
                ScrollViewReader {proxy in
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:22) {
                            ForEach(s.lines){line in
                                ConversationLine(line:line,accent:accent,s:s)
                            }
                            Color.clear.frame(height:1).id("end")
                        }.padding(24).frame(maxWidth:820).frame(maxWidth:.infinity)
                    }.id(s.threadID).onAppear{proxy.scrollTo("end",anchor:.bottom)}
                    .onChange(of:s.lines.last?.message){_,_ in proxy.scrollTo("end",anchor:.bottom)}
                }
            }
            if s.busy {
                HStack(spacing:10) {
                    Image(systemName:"waveform").foregroundStyle(accent)
                    Text(verbatim:s.stage).lineLimit(1).truncationMode(.middle)
                    Spacer()
                }.font(.callout.monospacedDigit()).padding(.horizontal,24).padding(.top,8)
            } else if let message=s.limitMessage {
                HStack{
                    Text(message).font(.callout)
                    Spacer()
                    Button("続きを生成"){s.resumeAnswer()}.buttonStyle(.borderedProminent)
                        .help("ツールを再実行せず、直前の回答を続けます")
                }.padding(.horizontal,22).padding(.top,10)
            }
            VStack(alignment:.leading,spacing:10){
                if s.mode=="web" {
                    Text("Web検索オン · 送信する検索語は外部サービスに渡ります").font(.caption).foregroundStyle(.secondary)
                }else if s.mode=="artifact" {
                    Text("成果物 · このMacでHTMLを作成します").font(.caption).foregroundStyle(.secondary)
                }else if let folder=s.folder, s.panel.isEmpty {
                    Label(folder.lastPathComponent,systemImage:"folder").font(.caption).foregroundStyle(.secondary)
                }
                TextField(s.profile.transform != nil ? "変換する文章を貼り付けてください":s.panel=="browser" ? "ページへの質問・移動・スクロール":s.mode=="web" ? "検索語を外部の検索サービスに送信":s.mode=="artifact" ? "作りたい成果物を説明":"メッセージを入力",text:$s.draft,axis:.vertical).lineLimit(2...8).textFieldStyle(.plain).font(.system(size:15)).focused($typing)
                    .background(ComposerReturn(focused:typing){s.ask()})
                HStack(spacing:12) {
                    Menu {
                        Button("エージェント一覧"){s.showLibrary=true}
                        Button("会話の指示"){s.showAgent=true}
                        if s.profile.transform==nil {
                            Divider()
                            Button("フォルダを選択"){s.choose()}
                            if s.settings.terminal && s.mode.isEmpty && s.panel.isEmpty && s.draft.isEmpty {
                                Button("今の日時"){s.submit("今の日時を教えて",mode:"")}
                            }
                            Button("ツール・連携"){s.settingsPage(1)}
                        }
                    } label:{Image(systemName:"plus").font(.title3).frame(width:24,height:24)}
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().disabled(s.busy).help("エージェント・ツール")
                    if s.profile.transform==nil {
                    HStack(spacing:10){
                        Button{s.panel="";s.mode=s.mode=="web" ? "":"web"}label:{
                            Label("Web",systemImage:"globe").labelStyle(.iconOnly).foregroundStyle(s.mode=="web" ? accent:Color.secondary)
                                .padding(5).background(s.mode=="web" ? accent.opacity(0.16):.clear,in:Capsule())
                        }.help("Web検索を切り替えます。オンの間は入力した検索語を外部に送ります。")
                        Button{s.panel="";s.mode=s.mode=="artifact" ? "":"artifact"}label:{
                            Label("成果物",systemImage:"doc.richtext").labelStyle(.iconOnly).foregroundStyle(s.mode=="artifact" ? accent:Color.secondary)
                                .padding(5).background(s.mode=="artifact" ? accent.opacity(0.16):.clear,in:Capsule())
                        }.help("ローカルで HTML を生成")
                        Button{s.mode="";if s.panel=="browser"{s.panel=""}else{s.show("browser")}}label:{
                            Label("ブラウザ",systemImage:"safari").labelStyle(.iconOnly).foregroundStyle(s.panel=="browser" ? accent:Color.secondary)
                        }.help("内蔵ブラウザを開く・閉じる")
                    }.buttonStyle(.plain).disabled(s.busy)
                    if s.folder != nil {Button{s.newChat(keepDraft:true)}label:{Image(systemName:"xmark.circle")}.buttonStyle(.plain).disabled(s.busy).help("フォルダを外して新しい会話を開始")}
                    } else {
                        Label("ローカル変換",systemImage:"lock").font(.callout).foregroundStyle(.secondary).fixedSize()
                    }
                    Spacer(minLength:2)
                    Button{s.showAgent=true}label:{
                        Label(s.profile.name ?? (s.profile.enabled ? "自律実行":s.profile.prompt.isEmpty ? "会話の指示":"指示を設定済み"),systemImage:"slider.horizontal.3").lineLimit(1)
                    }.buttonStyle(.plain).foregroundStyle(s.profile.configured ? accent:Color.secondary).disabled(s.busy).help("この会話の指示を編集")
                    if s.switching {
                        if s.stage.contains("%"){Button("中止"){s.send(["action":"stop"])}}
                    } else if s.busy {Button("停止"){if let job=s.browserJob{job.cancel();s.browser.page.stopLoading()}else{s.reading?.cancel();s.send(["action":"stop"])}}}
                    else {Button{s.ask();typing=true}label:{Image(systemName:"arrow.up").font(.headline).frame(width:30,height:30).background(accent,in:Circle()).foregroundStyle(.white)}.buttonStyle(.plain).keyboardShortcut(.return,modifiers:.command).disabled(s.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty).help("Enter で送信、Shift + Enter で改行")}
                }
            }.padding(16).background(.background,in:RoundedRectangle(cornerRadius:20))
                .overlay(RoundedRectangle(cornerRadius:20).stroke(typing ? accent.opacity(0.46):Color.secondary.opacity(0.25)))
                .shadow(color:.black.opacity(0.06),radius:10,y:4).frame(maxWidth:760).padding(20)
            if s.lines.isEmpty {
                if s.profile.transform==nil {
                    HStack(spacing:16){
                        Button{s.showLibrary=true}label:{Label("エージェント",systemImage:"person.2")}
                        Button{s.choose()}label:{Label("フォルダで作業",systemImage:"folder")}
                        Button{s.settingsPage(1)}label:{Label("ツールを設定",systemImage:"slider.horizontal.3")}
                    }.buttonStyle(.plain).foregroundStyle(.secondary).disabled(s.busy)
                }
                Spacer()
                Spacer().frame(maxHeight:55)
            }
            if s.profile.transform=="mask" && !s.lines.isEmpty {
                Text("マスク漏れがないか、共有前にご確認ください。").font(.caption).foregroundStyle(.secondary).padding(.bottom,10)
            }
        }
    }
}
#if !ALOCAL_TEST
@main struct Alocal:App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @StateObject var session=Session()
    @StateObject var updates=Updates()
    @AppStorage("automaticUpdates") var automatic=true
    var body:some Scene {
        Window("Alocal v\(updates.version)",id:"chat"){
            Content(updates:updates,s:session)
                .task(id:automatic) {
                    guard automatic else {updates.cancel();return}
                    while !Task.isCancelled {
                        updates.check()
                        do {try await Task.sleep(for:.seconds(6*3600))} catch {return}
                    }
                }
        }.defaultSize(width:980,height:710).windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after:.appInfo) {
                Text("現在のバージョン　v\(updates.version)")
                Button("ライセンス"){session.licensePage = .app}
                Toggle("自動アップデート",isOn:$automatic)
                Button(updates.status){updates.check()}.disabled(updates.checking || updates.installed)
                if let progress=updates.progress {Text(progress.label)}
                if updates.installed { Text("会話と下書きは終了時に消えます") }
            }
        }
    }
}
#endif
