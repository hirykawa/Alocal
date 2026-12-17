import WebKit

extension Browser {
    static func publicPage(_ url:URL?)->Bool {
        guard allowed(url),let host=url?.host?.lowercased(),
              url?.port==nil || url?.port==443,
              host.range(of:#"^([a-z0-9-]+\.)+[a-z]{2,}$"#,options:.regularExpression) != nil,
              ![".local",".localhost",".internal",".lan",".home"].contains(where:host.hasSuffix)
        else{return false}
        return true
    }
    func webView(_ view:WKWebView,decidePolicyFor response:WKNavigationResponse,decisionHandler:@escaping (WKNavigationResponsePolicy)->Void){
        if researchOnly && response.isForMainFrame {
            if let code=(response.response as? HTTPURLResponse)?.statusCode,code>=400 {loadError="HTTP \(code)"}
            if !response.canShowMIMEType || !Self.publicPage(response.response.url){loadError="対象外のページ"}
            if !loadError.isEmpty {decisionHandler(.cancel);return}
        }
        decisionHandler(.allow)
    }

    func related(topic:String="")->[WebSource]{
        guard let here=page.url else{return []}
        return Array(links.filter{link in
            guard let url=URL(string:link.url),Self.publicPage(url),url.host==here.host,url.path != here.path,
                  url.query==nil,url.fragment==nil else{return false}
            let term=topic.trimmingCharacters(in:.whitespacesAndNewlines)
            let label=link.title.trimmingCharacters(in:.whitespacesAndNewlines)
            if term.count>=2 && (label.caseInsensitiveCompare(term) == .orderedSame || url.lastPathComponent.caseInsensitiveCompare(term) == .orderedSame){return true}
            return link.title.range(of:"企業ページを見る|会社概要|会社情報|事業内容|サービス紹介|製品紹介|企業情報|ニュースリリース|^(about|company|products|services)$",options:[.regularExpression,.caseInsensitive]) != nil
        }.prefix(3))
    }
    func article(_ target:URL) async throws -> [String:String] {
        researchOnly=true
        page.frame=NSRect(x:0,y:0,width:1050,height:800)
        defer{page.stopLoading()}
        open(target.absoluteString)
        for tick in 0..<80 {
            try await Task.sleep(for:.milliseconds(100))
            if !loadError.isEmpty {throw URLError(.badServerResponse)}
            if loaded && !page.isLoading && (!isSearchEngine || tick>30) {break}
        }
        guard loaded,!page.isLoading,let url=page.url,Self.publicPage(url),!isSearchEngine else {
            loadError=isSearchEngine ? "転送先を確認できません":"タイムアウト"
            throw URLError(.timedOut)
        }
        for _ in 0..<5 {
            let value=try await page.callAsyncJavaScript("""
            const el=document.querySelector('article,main,[role=main]')||document.body;
            return (el?.innerText||'').replace(/[ \\t]+/g,' ').replace(/\\n+/g,'\\n').trim().slice(0,3200)
            """,arguments:[:],in:nil,contentWorld:.defaultClient)
            if let body=value as? String,body.count>=90,page.url==url,
               body.prefix(400).range(of:"captcha|verify you are human|just a moment|ロボットではない|enable javascript",options:[.caseInsensitive,.regularExpression])==nil {
                return ["url":url.absoluteString,"title":String((page.title ?? url.host ?? "").prefix(140)),"body":body]
            }
            try await Task.sleep(for:.milliseconds(200))
        }
        loadError="本文不足"
        throw URLError(.cannotParseResponse)
    }
}

extension Session {
    func readForAgent(_ request:String){
        struct Request:Decodable{let id:String;let index:Int;let attempt:Int}
        guard busy,["web","research"].contains(activeMode),
              let job=try? JSONDecoder().decode(Request.self,from:Data(request.utf8)) else{return}
        let hits=activeMode=="research" ? browser.candidates:browser.results
        guard hits.indices.contains(job.index),let url=URL(string:hits[job.index].url),Browser.publicPage(url) else{
            log.add(threadID,"browser_read","対象外のURL")
            send(["action":"browserReply","id":job.id,"page":[String:String]()]);return
        }
        let thread=threadID
        reading?.cancel()
        reading=Task{
            let start=Date()
            let reader=Browser()
            stage="本文を確認中 · 候補 \(job.index+1)"
            var data=(try? await reader.article(url)) ?? [:]
            if let final=data["url"],browser.visited.contains(final) {data=[:];reader.loadError="既読の転送先"}
            guard !Task.isCancelled,thread==threadID,busy else{return}
            if data["body"] != nil {
                browser.visited.insert(url.absoluteString)
                if let final=data["url"] {browser.visited.insert(final)}
                for link in reader.related(topic:browser.lastQuery) where browser.followLinks.count<6 && !browser.followLinks.contains(where:{$0.url==link.url}){
                    browser.followLinks.append(link)
                }
            }
            let host=URL(string:data["url"] ?? "")?.host ?? url.host ?? ""
            let result=data["body"].map{"\($0.count)文字"} ?? (reader.loadError.isEmpty ? "本文取得失敗":reader.loadError)
            log.add(thread,"browser_read","候補 \(job.index+1) · \(host) · \(Int(Date().timeIntervalSince(start)*1000))ms · \(result) · 試行 \(job.attempt)")
            send(["action":"browserReply","id":job.id,"page":data])
        }
    }
}

extension Session {
    // A follow-up on a Google results page stays on Google. Never send conversation text.
    func extendGoogleResearch(_ request:String) {
        let b=browser
        let corporate=b.results.contains{$0.title.contains("株式会社")}
        let query=String(b.lastQuery.prefix(220))+(corporate ? "株式会社":" 公式サイト")
        let started=Date()
        draft="";begin();stage="Google で追加の出典を検索中"
        browserJob=Task{
            let extra=Browser()
            defer{extra.page.stopLoading();browserJob=nil}
            extra.page.frame=NSRect(x:0,y:0,width:800,height:650)
            extra.submitQuery(query,google:true)
            var rows=[[String:String]]()
            for _ in 0..<70 {
                if Task.isCancelled {break}
                try? await Task.sleep(for:.milliseconds(100))
                if extra.loaded && !extra.page.isLoading && extra.isSearchEngine && extra.page.url?.path=="/search" {
                    rows=(try? await extra.searchRows()) ?? []
                    if !rows.isEmpty {break}
                }
            }
            busy=false;status="ローカル"
            guard !Task.isCancelled else{report("調査を停止しました。");return}
            let topic=b.lastQuery.components(separatedBy:" ").first ?? ""
            let additions=rows.compactMap{row -> WebSource? in
                guard let title=row["title"],let link=row["url"],Browser.publicPage(URL(string:link)),
                      (title+" "+(row["summary"] ?? "")).localizedCaseInsensitiveContains(topic),
                      !b.visited.contains(link),!b.candidates.contains(where:{$0.url==link}) else{return nil}
                return WebSource(title:title,url:link)
            }
            log.add(threadID,"browser_search","Google · 追加候補 \(additions.count)件 · \(Int(Date().timeIntervalSince(started)*1000))ms")
            let previous=b.candidates
            b.candidates=Array(additions.prefix(2))+previous.prefix(3)+additions.dropFirst(2).prefix(3)+previous.dropFirst(3)
            guard !b.candidates.isEmpty else{report("新しい候補を確認できませんでした。",failed:true);return}
            submit(request,mode:"research",page:b.lastQuery)
        }
    }
}

extension BrowserIntent {
    static func planned(_ name:String,_ value:String,request:String)->BrowserIntent? {
        let verbatim = !value.isEmpty && value.count<=240 && request.contains(value)
        switch name {
        case "browser_click" where verbatim:return .click(value)
        case "browser_type" where verbatim:return .fill(value)
        case "browser_search" where verbatim && request.contains("検索"):return .search(value)
        case "browser_scroll" where ["up","down","top","bottom"].contains(value):return .scroll(value)
        case "browser_back":return .back
        case "browser_open" where ["first","second","third"].contains(value):
            return .result(value=="first" ? 0:value=="second" ? 1:2)
        case "browser_read":return .question
        default:return nil
        }
    }
}
extension Session {
    func planBrowser(_ text:String){
        draft="";begin();stage="Pi がブラウザ操作を選択中"
        activeMode="plan"
        planning=(text,browser.page.url)
        plannedAction=nil
        log.add(threadID,"ブラウザ操作の選択",text)
        send(["action":"prompt","mode":"plan","text":text])
    }
    func applyPlan(){
        defer{planning=nil;plannedAction=nil}
        guard let (text,url)=planning,url==browser.page.url,panel=="browser",let plannedAction else{
            report("操作を確定できませんでした。対象や動作を指定してください。",failed:true);return
        }
        browserRequest(text,plannedAction)
    }
}
