import SwiftUI
import WebKit

struct WebSource:Codable {
    let title:String
    let url:String
}

struct Surface:NSViewRepresentable {
    let page:WKWebView
    func makeNSView(context:Context)->WKWebView {page}
    func updateNSView(_ nsView:WKWebView,context:Context){}
}

@MainActor final class Browser:NSObject,ObservableObject,WKNavigationDelegate {
    @Published var address=""
    @Published var status="HTTPS のページを開けます"
    @Published var loaded=false
    @Published var links=[WebSource]()
    var lastQuery=""
    var finished:((Bool)->Void)?
    var record:((String,String)->Void)?
    func finish(_ success:Bool){let callback=finished;finished=nil;callback?(success)}
    let page:WKWebView
    override init(){
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        page=WKWebView(frame:.zero,configuration:config)
        super.init()
        page.navigationDelegate=self
        page.allowsBackForwardNavigationGestures=true
    }
    static func allowed(_ url:URL?)->Bool {
        guard let url,url.scheme=="https",url.host != nil,url.user==nil,url.password==nil else{return false}
        return true
    }
    func open(_ raw:String){
        let text=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let url=URL(string:text.contains("://") ? text:"https://"+text),Self.allowed(url) else{
            status="HTTPS の URL を指定してください";finish(false);return
        }
        address=url.absoluteString
        loaded=false
        page.load(URLRequest(url:url))
    }
    func webView(_ view:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping (WKNavigationActionPolicy)->Void){
        guard Self.allowed(action.request.url),!action.shouldPerformDownload else{decisionHandler(.cancel);return}
        if action.targetFrame==nil {
            decisionHandler(.cancel)
            if action.navigationType == .linkActivated {view.load(action.request)}
        } else {decisionHandler(.allow)}
    }
    func webView(_ view:WKWebView,didStartProvisionalNavigation navigation:WKNavigation!){
        loaded=false;links=[];status="読み込み中…"
    }
    func webView(_ view:WKWebView,didFinish navigation:WKNavigation!){
        address=view.url?.absoluteString ?? ""
        status=view.title ?? address
        loaded=true
        record?("ページ表示",view.url?.host ?? "")
        finish(true)
        view.evaluateJavaScript("""
        Array.from(document.links).filter(a=>a.protocol==='https:' && a.innerText.trim() && a.getClientRects().length)
          .slice(0,120).map(a=>[a.innerText.trim().slice(0,100),a.href])
        """){[weak self] value,_ in
            guard let self,view.url?.absoluteString==self.address,let rows=value as? [[String]] else{return}
            self.links=rows.filter{$0.count==2}.map{WebSource(title:$0[0],url:$0[1])}
        }
    }
    func webView(_ view:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){
        if (error as NSError).code != NSURLErrorCancelled {status="ページを開けませんでした";finish(false)}
    }
    func webView(_ view:WKWebView,didFail navigation:WKNavigation!,withError error:Error){status="読み込みに失敗しました";finish(false)}
    func scroll(_ down:Bool){
        page.evaluateJavaScript(down ? "window.scrollBy(0,innerHeight*0.8)":"window.scrollBy(0,-innerHeight*0.8)")
    }
    func read(_ session:Session,question:String){
        guard loaded,!session.busy,let url=page.url else{status="先にアドレス欄からページを開いてください";return}
        let thread=session.threadID
        let draft=session.draft
        page.evaluateJavaScript("(document.querySelector('article,main')||document.body).innerText.slice(0,8000)"){[weak self] value,_ in
            guard let self,session.threadID==thread,session.panel=="browser",session.draft==draft,!session.busy,self.page.url==url else{return}
            guard let text=value as? String,!text.isEmpty else{session.report("本文を取得できませんでした。",failed:true);return}
            session.submit(question,mode:"page",page:text)
            if draft != question {session.draft=draft}
            session.sources=[WebSource(title:self.page.title ?? "表示中のページ",url:url.absoluteString)]
        }
    }
}

struct BrowserPanel:View {
    @ObservedObject var s:Session
    @ObservedObject var browser:Browser
    var body:some View {
        VStack(spacing:8){
            HStack {
                Button{browser.page.goBack()}label:{Image(systemName:"chevron.left")}.help("戻る")
                Button{browser.page.goForward()}label:{Image(systemName:"chevron.right")}.help("進む")
                TextField("URLまたは検索語",text:$browser.address).onSubmit{s.goAddress()}
                Button{s.goAddress()}label:{Image(systemName:"arrow.right.circle")}.help("開く")
                Button{s.panel=""}label:{Image(systemName:"xmark")}.help("閉じる")
            }.padding(.horizontal,12).padding(.top,12)
            HStack{
                Text(verbatim:browser.status).lineLimit(1).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Menu("リンク"){
                    ForEach(browser.links.indices,id:\.self){i in
                        Button(browser.links[i].title){browser.open(browser.links[i].url)}
                    }
                }.fixedSize().disabled(browser.links.isEmpty)
                Button("要約"){browser.read(s,question:"このページの要点を日本語でまとめて")}.disabled(!browser.loaded || s.busy)
            }.padding(.horizontal,12)
            Surface(page:browser.page)
            Text("「会社概要をクリック」「一番下までスクロール」「戻って」などを入力。ボタンを押す前に確認します。")
                .font(.caption).foregroundStyle(.secondary).padding([.horizontal,.bottom],10)
        }
    }
}

struct ArtifactPanel:View {
    @ObservedObject var s:Session
    @ViewState var editing=false
    @ViewState private var javascript=true
    @ViewState private var revision=0
    var body:some View {
        VStack(spacing:10){
            HStack {
                Label("成果物",systemImage:"doc.richtext").font(.headline)
                Spacer()
                Button(editing ? "プレビュー":"編集"){editing.toggle()}
                Button("保存"){
                    let panel=NSSavePanel()
                    panel.nameFieldStringValue="Alocal."+s.format
                    if panel.runModal() == .OK,let url=panel.url{
                        do{try s.artifact.write(to:url,atomically:true,encoding:.utf8)}
                        catch{NSAlert(error:error).runModal()}
                    }
                }
                Button{s.panel=""}label:{Image(systemName:"xmark")}.help("閉じる")
            }.padding(.horizontal,12).padding(.top,12)
            Divider()
            if editing {
                TextEditor(text:$s.artifact).font(.body.monospaced()).padding(10)
            }else if s.format=="md"{
                ScrollView{MarkdownAnswer(source:s.artifact).padding(18)}.environment(\.openURL,OpenURLAction{_ in .discarded})
            }else{
                LocalPreview(source:s.artifact,javascript:javascript).id("\(javascript)-\(revision)")
            }
            if s.format != "md" {
                HStack {
                    Toggle("JavaScript",isOn:$javascript).toggleStyle(.switch).controlSize(.small)
                    Spacer()
                    Text("ローカル実行").foregroundStyle(.secondary)
                    Button{revision+=1}label:{Label("再実行",systemImage:"arrow.clockwise")}.disabled(editing)
                }.font(.callout).padding(.horizontal,12)
            }
            Text("編集内容は閉じる前に保存してください。")
                .font(.caption).foregroundStyle(.secondary).padding(.bottom,10)
        }
    }
}

extension Session {
    func show(_ name:String){
        sidebar=false;panel=name
    }
    func goAddress(){
        let raw=browser.address.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !busy,!raw.isEmpty else{return}
        if raw.contains("://") || (!raw.contains(" ") && raw.contains(".")) {openTarget(raw)}
        else{browserRequest(raw+"を検索して",.search(raw))}
    }
    func browse(_ url:String){
        mode="";show("browser");browser.open(url)
    }
    func preview(_ message:String){
        mode=""
        let blocks=MarkdownBlock.parse(message)
        if let b=blocks.first(where:{["html","svg","htm"].contains($0.code?.lowercased() ?? "-")}){
            artifact=String(b.text.characters);format=b.code?.lowercased()=="svg" ? "svg":"html"
        }else{
            let raw=message.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
            format=raw.hasPrefix("<svg") ? "svg":(raw.hasPrefix("<html") || raw.hasPrefix("<!doctype") ? "html":"md")
            artifact=message
        }
        show("artifact")
    }
    var lastResults:[WebSource] {
        lines.last(where:{$0.references.count>0 && $0.who != "ページ"})?.references ?? []
    }
    func report(_ message:String,failed:Bool=false){
        log.add(threadID,failed ? "操作失敗":"ブラウザ",message)
        lines.append(Line(who:"Alocal",message:message))
    }
    func openTarget(_ target:String,summary:Bool=false){
        let b=browser
        b.finished={ [weak self,weak b] success in
            guard let self,let b,self.browser===b else{return}
            self.log.add(self.threadID,success ? "表示完了":"読み込み失敗",b.page.url?.host ?? "ページ")
            if !success {self.report("ページを開けませんでした。URL と接続を確認してください。",failed:true)}
            else if summary && !self.busy && self.panel=="browser" {b.read(self,question:"開いたページを日本語で要約して")}
        }
        browse(target)
    }
    func runBrowserSearch(_ query:String,request:String,answer:Bool){
        let b=browser
        draft="";begin();stage="検索欄を確認中"
        lines.append(Line(who:"あなた",message:request))
        log.add(threadID,"ブラウザ指示",request)
        log.add(threadID,"検索語",query)
        browserJob=Task{
            defer{browserJob=nil}
            do {
                let origin=b.page.url
                let outcome=try await b.fill(query,submit:true)
                try Task.checkCancellation()
                guard origin==b.page.url && panel=="browser" else{throw CancellationError()}
                log.add(threadID,"検索欄",outcome=="ready" || outcome=="manual" ? "入力確認済み":"検索URLに移動")
                stage="ブラウザで検索中"
                b.submitQuery(query)
                for _ in 0..<150 {
                    try await Task.sleep(for:.milliseconds(100))
                    if b.loaded && !b.page.isLoading {break}
                }
                guard b.loaded,!b.page.isLoading,b.isSearchEngine,b.page.url?.path != "/sorry/index",
                      let landed=b.page.url,URLComponents(url:landed,resolvingAgainstBaseURL:false)?.queryItems?.contains(where:{$0.value==query})==true else{throw URLError(.cannotLoadFromNetwork)}
                var rows=[[String:String]]()
                for _ in 0..<12 {
                    rows=(try? await b.searchRows()) ?? []
                    if !rows.isEmpty {break}
                    try await Task.sleep(for:.milliseconds(200))
                }
                try Task.checkCancellation()
                guard b.page.url==landed,panel=="browser" else{throw CancellationError()}
                guard !rows.isEmpty else{throw URLError(.cannotParseResponse)}
                stage="検索結果を照合中"
                activeMode=answer ? "web":"navigate"
                send(["action":"prompt","text":request,"mode":activeMode,"page":query,"browserHits":rows,"settings":settings.dictionary])
            }catch{
                busy=false;status="ローカル";afterSearch=nil
                report(error is CancellationError ? "ブラウザ検索を中止しました。":"検索結果を読み取れませんでした。ブラウザの画面を確認するか、「Web」で検索してください。",failed:true)
            }
        }
    }
    func browserRequest(_ text:String,_ intent:BrowserIntent){
        let b=browser
        let summary=text.contains("要約") || text.contains("まとめて")
        if case .question=intent {
            if !b.loaded {
                if b.page.isLoading {b.status="読み込みが終わってから質問してください";return}
                if !text.contains("ページ") && !text.contains("要約") {browserRequest(text,.search(text));return}
                report("まだページがありません。アドレス欄にURLまたは検索語を入力してください。",failed:true);return
            }
            b.read(self,question:text);return
        }
        if case .fill(let word)=intent {
            let query=word.isEmpty ? b.lastQuery:word
            guard !query.isEmpty else{report("検索欄に入れる言葉を指定してください。",failed:true);return}
            draft="";log.add(threadID,"検索欄への入力",text)
            lines.append(Line(who:"あなた",message:text))
            if !b.loaded {report("ページの読み込み後にもう一度お試しください。",failed:true);return}
            Task {
                let state=try? await b.fill(query,submit:false)
                guard browser===b else{return}
                if state=="filled" {b.lastQuery=query;report("検索欄に「"+query+"」を入力しました。未送信です。")}
                else{report(state=="multiple" ? "検索欄が複数あります。使用する欄をクリックしてください。":"表示中のページに入力できる検索欄が見つかりません。",failed:true)}
            }
            return
        }
        if case .search(let term)=intent {
            let query=term.isEmpty ? b.lastQuery:term
            guard !query.isEmpty else{report("検索語を指定してください。",failed:true);return}
            b.lastQuery=query
            let open=text.contains("開") || text.contains("移動") || text.contains("アクセス") || text.contains("表示") || summary
            let index=text.firstMatch(of:#/([1-9])(?:件|番|つ)目/#).flatMap{Int($0.1)} ?? 1
            afterSearch=open ? (index-1,summary):nil
            let answer=text.contains("調べて") || text.contains("教えて")
            if b.loaded && b.isSearchEngine && panel=="browser" && !open {
                runBrowserSearch(query,request:text,answer:answer)
                return
            }
            submit(text,mode:open || !answer ? "navigate":"web",page:query)
            return
        }
        draft="";mode="";show("browser")
        log.add(threadID,"ブラウザ指示",text)
        lines.append(Line(who:"あなた",message:text))
        switch intent {
        case .home:report("アドレス欄にURLまたは検索語を入力できます。")
        case .address(let url):openTarget(url,summary:summary)
        case .result(let index):
            let hits=lastResults
            guard hits.indices.contains(index) else{report("指定した番号の出典がありません。",failed:true);return}
            openTarget(hits[index].url,summary:summary)
        case .back:
            if b.page.canGoBack {b.page.goBack()}else{report("これ以上戻れません。",failed:true)}
        case .forward:
            if b.page.canGoForward {b.page.goForward()}else{report("次のページがありません。",failed:true)}
        case .reload:b.page.reload()
        case .find(let word):
            b.page.find(word,configuration:WKFindConfiguration()){[weak self] result in
                guard let self,self.browser===b else{return}
                self.report(result.matchFound ? "該当箇所を表示しました。":"ページ内に見つかりません。",failed:!result.matchFound)
            }
        case .scroll(let direction):
            Task {
                let moved=try? await b.move(direction)
                guard browser===b else{return}
                report(moved==true ? "スクロールしました。":"これ以上スクロールできません。",failed:moved != true)
            }
        case .click(let target):
            guard b.loaded,let url=b.page.url else{report("ページを開いてから操作してください。",failed:true);return}
            Task {
                let hit=try? await b.locate(target)
                guard browser===b,b.page.url==url,panel=="browser",!busy else{return}
                if let next=hit?["url"]{openTarget(next,summary:summary)}
                else if let label=hit?["button"]{
                    pendingButton=(url,label)
                    approval="ブラウザでボタンを押します。フォームの送信や変更が行われる場合があります。\n\n"+(url.host ?? "")+"\n"+label
                }else{report(hit?["error"] ?? "操作できませんでした。",failed:true)}
            }
        default:break
        }
    }
}
