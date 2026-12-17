import WebKit

@main struct BrowserTests {
    @MainActor static func main() async throws {
        _=NSApplication.shared
        let cases:[(String,BrowserIntent)]=[
            ("SampleTech を調べて",.search("SampleTech")),("検索欄に入れて欲しい",.fill("")),("検索欄にSampleTechを入力して",.fill("SampleTech")),("SampleTechを検索欄に入れて",.fill("SampleTech")),
            ("会社概要をクリック",.click("会社概要")),
            ("「詳しく見る」を押して",.click("詳しく見る")),
            ("一番下までスクロールして",.scroll("bottom")),
            ("2番目のリンクを開いて",.result(1)),
            ("SampleTechを検索して",.search("SampleTech")),
            ("ブラウザでAppleの公式サイトを開いて",.search("Appleの公式サイト")),
            ("https://example.org/を開いて要約して",.address("https://example.org/")),
            ("前のページに戻って",.back),("このページを要約して",.question)]
        for (text,want) in cases{
            let got=BrowserIntent.parse(text,active:true,hasResults:true)
            if got != want {print("FAIL",text,String(describing:got));exit(1)}
        }
        precondition(BrowserIntent.parse("GoogleでSampleTechを調べて",active:false,hasResults:false) == .google("SampleTech"))
        precondition(BrowserIntent.parse("ブラウザで開いて",active:false,hasResults:true) == .showResults)
        precondition(BrowserIntent.parse("SampleTechと入れて",active:true,hasResults:true) == .fill("SampleTech"))
        precondition(BrowserIntent.parse("色々操作して情報を集めて",active:true,hasResults:true) == .research)
        precondition(BrowserIntent.parse("それを開いて",active:false,hasResults:true) == .result(0))
        for url in ["http://example.org","https://localhost","https://127.0.0.1","https://[::1]","https://host.local","https://user@example.org"]{
            precondition(!Browser.publicPage(URL(string:url)))
        }
        precondition(Browser.publicPage(URL(string:"https://www.example.org/about")))
        precondition(BrowserIntent.planned("browser_type","secret",request:"それを入力") == nil)
        precondition(BrowserIntent.planned("browser_click","料金",request:"料金を選ぶ") == .click("料金"))
        precondition(BrowserIntent.planned("browser_open","https://other.example",request:"開く") == nil)
        precondition(BrowserIntent.planned("browser_scroll","down",request:"下げて") == .scroll("down"))
        let b=Browser()
        let view=b.page
        view.frame=NSRect(x:0,y:0,width:600,height:300)
        view.navigationDelegate=nil
        view.loadHTMLString("""
        <input name="q"><input type="password" name="s"><main style="height:4000px"><button onclick="this.innerText='Done'">詳細</button></main>
        """,baseURL:nil)
        for _ in 0..<100 {try await Task.sleep(for:.milliseconds(50));if !view.isLoading {break}}
        _=try await view.evaluateJavaScript("document.body.insertAdjacentHTML('afterbegin','<a href=\"https://example.org/about\">会社概要</a>');true")
        let filled=try await b.fill("SampleTech",submit:false)
        let value=try await view.evaluateJavaScript("document.querySelector('input').value") as? String
        precondition(filled=="filled" && value=="SampleTech")
        let hit=try await b.locate("会社概要")
        precondition(hit["url"]=="https://example.org/about")
        let before=try await b.locate("詳細")
        precondition(before["button"]=="詳細")
        let clicked=try await b.locate("詳細",perform:true)
        precondition(clicked["clicked"]=="詳細")
        let after=try await b.locate("Done")
        precondition(after["button"]=="Done")
        let moved=try await b.move("bottom")
        precondition(moved)
        let top=try await b.move("top")
        precondition(top)
        print("Navigation, live link lookup, click and scroll passed")
    }
}
