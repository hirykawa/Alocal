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
            status="HTTPS の URL を指定してください";return
        }
        address=url.absoluteString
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
        view.evaluateJavaScript("""
        Array.from(document.links).filter(a=>a.protocol==='https:' && a.innerText.trim() && a.getClientRects().length)
          .slice(0,120).map(a=>[a.innerText.trim().slice(0,100),a.href])
        """){[weak self] value,_ in
            guard let self,view.url?.absoluteString==self.address,let rows=value as? [[String]] else{return}
            self.links=rows.filter{$0.count==2}.map{WebSource(title:$0[0],url:$0[1])}
        }
    }
    func webView(_ view:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){
        if (error as NSError).code != NSURLErrorCancelled {status="ページを開けませんでした"}
    }
    func webView(_ view:WKWebView,didFail navigation:WKNavigation!,withError error:Error){status="読み込みに失敗しました"}
    func scroll(_ down:Bool){
        page.evaluateJavaScript(down ? "window.scrollBy(0,innerHeight*0.8)":"window.scrollBy(0,-innerHeight*0.8)")
    }
    func read(_ session:Session,question:String){
        guard loaded,!session.busy,let url=page.url else{status="先にアドレス欄からページを開いてください";return}
        let thread=session.threadID
        let draft=session.draft
        page.evaluateJavaScript("(document.querySelector('article,main')||document.body).innerText.slice(0,8000)"){[weak self] value,_ in
            guard let self,session.threadID==thread,session.panel=="browser",session.draft==draft,!session.busy,self.page.url==url else{return}
            guard let text=value as? String,!text.isEmpty else{self.status="本文を取得できませんでした";return}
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
                TextField("https://…",text:$browser.address).onSubmit{browser.open(browser.address)}
                Button{browser.open(browser.address)}label:{Image(systemName:"arrow.right.circle")}.help("開く")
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
            Text("入力欄で「下にスクロール」「戻る」「『詳細』を開いて」。質問すると本文の先頭をローカルで読み取ります。")
                .font(.caption).foregroundStyle(.secondary).padding([.horizontal,.bottom],10)
        }
    }
}

// A separate nonpersistent renderer. Never give a generated document browser privileges.
struct LocalPreview:NSViewRepresentable {
    let source:String
    final class Guard:NSObject,WKNavigationDelegate {
        var rendered:String?
        func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping (WKNavigationActionPolicy)->Void){
            decisionHandler(action.request.url?.absoluteString=="about:blank" && action.navigationType == .other ? .allow:.cancel)
        }
    }
    func makeCoordinator()->Guard {Guard()}
    func makeNSView(context:Context)->WKWebView {
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript=false
        let view=WKWebView(frame:.zero,configuration:config)
        view.navigationDelegate=context.coordinator
        return view
    }
    func updateNSView(_ view:WKWebView,context:Context){
        guard context.coordinator.rendered != source else{return}
        context.coordinator.rendered=source
        let policy="""
        <!doctype html><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:; base-uri 'none'; form-action 'none'; frame-src 'none'"><meta http-equiv="x-dns-prefetch-control" content="off">
        <style>body{font:16px system-ui;padding:12px;overflow-wrap:anywhere}svg,img{max-width:100%}</style>
        """
        view.loadHTMLString(policy+source,baseURL:nil)
    }
}

struct ArtifactPanel:View {
    @ObservedObject var s:Session
    @ViewState var editing=false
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
                LocalPreview(source:s.artifact)
            }
            Text("ローカルプレビュー · 外部通信とスクリプトは無効です。編集内容は閉じる前に保存してください。")
                .font(.caption).foregroundStyle(.secondary).padding(10)
        }
    }
}

extension Session {
    func show(_ name:String){
        sidebar=false;panel=name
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
    func browserRequest(_ text:String){
        if (text.hasPrefix("https://") || text.contains("開いて")),let url=text.firstMatch(of:#/https:\/\/[^\s「」『』<>]+/#) {
            let raw=String(url.output).components(separatedBy:"を開")[0]
            draft="";browse(raw);return
        }
        let b=browser
        switch text {
        case "戻る","戻って","前のページに戻って":b.page.goBack()
        case "進む","進んで":b.page.goForward()
        case "下へ","下にスクロール","下にスクロールして":b.scroll(true)
        case "上へ","上にスクロール","上にスクロールして":b.scroll(false)
        case "再読み込み","更新して":b.page.reload()
        default:
            if let match=text.firstMatch(of:#/[「『](.+?)[」』]を開/#) {
                let target=String(match.1)
                guard let link=b.links.first(where:{$0.title==target}) ?? b.links.first(where:{$0.title.contains(target)}) else{b.status="該当するリンクが見つかりません";return}
                b.open(link.url)
            }else{
                b.read(self,question:text);return
            }
        }
        draft=""
    }
}
