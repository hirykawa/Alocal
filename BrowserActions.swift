import Foundation
import WebKit

enum BrowserIntent:Equatable {
    case fill(String), address(String), search(String), result(Int), click(String), back, forward, reload, scroll(String), find(String), question, home, research, google(String), showResults
    static func parse(_ input:String,active:Bool,hasResults:Bool)->BrowserIntent? {
        let raw=input.trimmingCharacters(in:.whitespacesAndNewlines)
        let explicit=raw.hasPrefix("ブラウザ") || raw.hasPrefix("内蔵ブラウザ")
        let text=raw.replacingOccurrences(of:#"^(内蔵)?ブラウザ[ー]?(を開いて)?[でをに、 ]*"#,with:"",options:.regularExpression)
            .replacingOccurrences(of:#"(してください|ください|下さい|お願い)?[。！!\s]*$"#,with:"",options:.regularExpression)
        if let m=text.firstMatch(of:#/^(?i:google|グーグル)(?:で|を使って)\s*(.+)$/#){
            let term=String(m.1).replacingOccurrences(of:#"(?:について|を|で)?(?:詳しく)?(?:調べて|検索して|探して|情報を集めて).*"#,with:"",options:.regularExpression).trimmingCharacters(in:CharacterSet(charactersIn:" 「」『』"))
            if !term.isEmpty || String(m.1)=="検索して" {return .google(term)}
            return .google(String(m.1))
        }
        if !explicit && hasResults && ["それを開いて","開いて","そのページを開いて","最初の結果を開いて"].contains(text){return .result(0)}
        if let m=text.firstMatch(of:#/^(.+?)(?:について|を|の)(?:詳しく調べて|もっと調べて|情報を集めて)/#),active || explicit, !["それ","これ","その会社","この会社"].contains(String(m.1)){return .search(String(m.1))}
        if (active || hasResults || explicit) && text.range(of:#"情報を集め|情報収集|もっと調べ|さらに調べ|深掘り|詳しく調べ|複数の?(ページ|サイト)|色々操作|いろいろ操作"#,options:.regularExpression) != nil{return .research}
        if hasResults && ["結果をまとめて","検索結果をまとめて","結果を要約して"].contains(text){return .research}
        if active || explicit {
            if let m=text.firstMatch(of:#/^(.+?)(?:と|を)(?:入れて|入力して|打ち込んで)(?:ほしい|欲しい)?$/#),!text.contains("欄"),!text.contains("検索ボックス"){
                let value=String(m.1).trimmingCharacters(in:CharacterSet(charactersIn:" 「」『』\""))
                return .fill(["それ","そこに","同じもの"].contains(value) ? "":value)
            }
            if ["そこに入力して","そこに入れて","入力して"].contains(text){return .fill("")}
            let quoted=text.firstMatch(of:#/[「『"“](.+?)[」』"”]/#).map{String($0.1)}
            if let field=text.range(of:#"検索(?:欄|ボックス|バー|フォーム|窓)|入力欄"#,options:.regularExpression),
               text.range(of:#"入れ|入力|打ち込|書いて|セット|貼り付け"#,options:.regularExpression) != nil{
                let prefix=String(text[..<field.lowerBound]).trimmingCharacters(in:.whitespaces).replacingOccurrences(of:#"を$|^(この|その|ここの|上の|Googleの|グーグルの|ページの)$"#,with:"",options:.regularExpression)
                let suffix=String(text[field.upperBound...]).trimmingCharacters(in:.whitespaces).replacingOccurrences(of:#"^[にへで ]+|(?:を|と)?(?:入れ|入力|打ち込|書いて|セット|貼り付け).*"#,with:"",options:.regularExpression)
                let term=(quoted ?? (suffix.isEmpty ? prefix:suffix)).trimmingCharacters(in:.whitespacesAndNewlines)
                return .fill(["それ","さっきの","同じもの","前の検索語"].contains(term) ? "":term)
            }
            if ["検索","検索して","それで検索して","検索を実行して","検索してほしい"].contains(text){return .search("")}
        }
        let action=text.contains("開") || text.contains("アクセス") || text.contains("移動") || text.contains("表示") || text.contains("見て")
        if let m=text.firstMatch(of:#/https?://[^\s「」『』<>、。]+/#),action || active || text.hasPrefix("https://"){
            let address=String(m.output).replacingOccurrences(of:#"(を開|を表示|を見|にアクセス|に移動|を要約|について).*"#,with:"",options:.regularExpression)
            return .address(address)
        }
        if let m=text.firstMatch(of:#/^(?:出典|検索結果|結果|上から)?(?:の)?\s*\[?([1-9][0-9]?)\]?(?:つ目|件目|番目|番|個目)?(?:の(?:サイト|記事|ページ|リンク|結果))?(?:を|に)?(?:開|見|クリック|移動|アクセス|表示|要約)/#),hasResults{return .result(Int(m.1)!-1)}
        if explicit && (text.isEmpty || text=="開いて"){return hasResults && raw.contains("で開") ? .showResults:.home}
        if let m=text.firstMatch(of:#/^([a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+(?:\/[a-zA-Z0-9./_%-]*)?)(?:を開いて|にアクセスして|を表示して)?$/#),active || explicit || action{return .address(String(m.1))}
        if ["googleを開いて","google開いて","グーグルを開いて","googleにアクセスして","googleを表示して"].contains(text.lowercased()){return .address("https://www.google.com/")}
        if !active && !explicit && !(action && (text.contains("サイト") || text.contains("ホームページ") || text.contains("ウェブ") || text.contains("Web"))) {return nil}
        if text.range(of:#"^(?:前のページに|一つ|ひとつ)?戻(?:る|って|して)?$"#,options:.regularExpression) != nil{return .back}
        if ["進む","進んで","次に進んで"].contains(text){return .forward}
        if ["再読み込み","再読み込みして","リロード","リロードして","更新して"].contains(text){return .reload}
        if ["少し下げて","下げて","もう少し下","下にずらして"].contains(text){return .scroll("down")}
        if ["少し上げて","上げて","もう少し上","上にずらして"].contains(text){return .scroll("up")}
        if text.contains("スクロール") || ["下へ","上へ","一番下まで","一番上まで","一番下に移動","一番上に移動"].contains(text){
            if text.contains("一番上") || text.contains("先頭") || text.contains("トップ"){return .scroll("top")}
            if text.contains("一番下") || text.contains("最後") || text.contains("末尾"){return .scroll("bottom")}
            return .scroll(text.contains("上") ? "up":"down")
        }
        let quoted=text.firstMatch(of:#/[「『"“](.+?)[」』"”]/#).map{String($0.1)}
        if text.contains("ページ内") && (text.contains("検索") || text.contains("探し")){
            return .find(quoted ?? text.replacingOccurrences(of:"ページ内で",with:"").components(separatedBy:"を").first!)
        }
        if let m=text.firstMatch(of:#/^(.+?)(?:について|を|で)?(?:検索|調べて|探して)/#),!text.contains("ボタン"),!text.contains("押して"),!text.contains("クリック") {
            return .search((quoted ?? String(m.1)).trimmingCharacters(in:.whitespacesAndNewlines))
        }
        if let m=text.firstMatch(of:#/^(.+?)(?:を|に|へ)?(?:クリック|押して|タップ|開いて|開く|表示して|移動して|アクセス)/#) {
            let name=quoted ?? String(m.1).replacingOccurrences(of:#"^(このページの|ページの|リンクの|上の|次の)|(?:の)?(?:リンク|ボタン)$"#,with:"",options:.regularExpression).trimmingCharacters(in:.whitespacesAndNewlines)
            guard !name.isEmpty else{return .home}
            if text.contains("クリック") || text.contains("押して") || text.contains("タップ") || (active && !text.contains("公式サイト") && !text.contains("ホームページ")) {return .click(name)}
            return .search(name)
        }
        return active || explicit ? .question:nil
    }
}

extension Browser {
    func searchRows() async throws -> [[String:String]] {
        let value=try await page.callAsyncJavaScript("""
        const out=[];
        for (const a of document.links){
          const heading=a.querySelector('h3,[role=heading]')||a.closest('h2,h3');
          if(!heading || !a.getClientRects().length)continue;
          const u=new URL(a.href);
          let url=u.href;
          if(u.origin===location.origin && u.pathname==='/url'){
            const target=u.searchParams.get('url')||u.searchParams.get('q')||'';
            if(target.startsWith('https://'))url=target;
          }
          else if(u.origin===location.origin)continue;
          if(!url.startsWith('https://')||url.length>2048)continue;
          const domain=a.querySelector('cite')?.innerText?.split(' ')[0]||'';
          const title=(heading.innerText.trim()+(domain?' · '+domain:'')).slice(0,150);
          const summary=(a.closest('li.b_algo')||a.parentElement.parentElement).innerText.replace(a.innerText,'').trim().slice(0,420);
          out.push({title,summary,url});
          if(out.length===14)break;
        }
        return out;
        """,arguments:[:],in:nil,contentWorld:.defaultClient)
        return value as? [[String:String]] ?? []
    }
    var isSearchEngine:Bool {
        ["google.com","www.google.com","www.google.co.jp","google.co.jp","search.yahoo.co.jp","www.bing.com","duckduckgo.com"].contains(page.url?.host ?? "")
    }
    func fill(_ query:String,submit:Bool) async throws -> String {
        let result=try await page.callAsyncJavaScript("""
        const fields=Array.from(document.querySelectorAll('input,textarea')).filter(el=>{
          if(el.readOnly||el.disabled||!el.getClientRects().length||getComputedStyle(el).visibility!=='visible')return false;
          if(!['text','search','textarea'].includes(el.type))return false;
          return el.type==='search'||el.matches('[role=searchbox]')||el.closest('[role=search]')||
           ['q','p','query','keyword','search','s'].includes(el.name)||
           /検索|search/i.test([el.placeholder,el.getAttribute('aria-label')].join(' '));
        });
        if(!fields.length)return 'missing';
        const field=fields.find(el=>el===document.activeElement)||fields[0];
        if(fields.length>1&&!fields.includes(document.activeElement))return 'multiple';
        const proto=field instanceof HTMLInputElement?HTMLInputElement.prototype:HTMLTextAreaElement.prototype;
        field.scrollIntoView({block:'center'});
        field.focus();
        Object.getOwnPropertyDescriptor(proto,'value').set.call(field,query);
        for(const event of ['input','change']) field.dispatchEvent(new Event(event,{bubbles:true,composed:true}));
        await new Promise(resolve=>setTimeout(resolve,80));
        if(!field.isConnected||field.value!==query)return 'failed';
        if(!submit)return 'filled';
        const form=field.form;
        if(!form||form.method!=='get'||new URL(form.action).origin!==location.origin ||
           form.querySelector('input[type=password],input[type=file]'))return 'manual';
        return 'ready';
        """,arguments:["query":query,"submit":submit],in:nil,contentWorld:.defaultClient)
        return result as? String ?? "failed"
    }
    func submitQuery(_ query:String,google:Bool=false) {
        guard let host=google ? "www.google.com":(isSearchEngine ? page.url?.host:nil) else{return}
        var parts=URLComponents()
        parts.scheme="https";parts.host=host;parts.path=host=="duckduckgo.com" ? "/":"/search"
        parts.queryItems=[URLQueryItem(name:host=="search.yahoo.co.jp" ? "p":"q",value:query)]
        if host.hasPrefix("www.google.") {parts.queryItems?.append(URLQueryItem(name:"udm",value:"14"))}
        if let url=parts.url {open(url.absoluteString)}
    }

    // Re-query the rendered DOM at execution time. Keep button actions separate from navigation.
    func locate(_ target:String,perform:Bool=false) async throws -> [String:String] {
        let value=try await page.callAsyncJavaScript("""
        const norm = s => (s||'').normalize('NFKC').toLowerCase().replace(/\\s+/g,'');
        const nodes = [...document.querySelectorAll('a[href],button,[role=button],[role=link],input[type=submit],summary')];
        const rows = nodes.filter(n=>n.getClientRects().length && getComputedStyle(n).visibility==='visible'
            && !n.disabled && n.getAttribute('aria-disabled')!=='true')
          .map(n=>({n,label:(n.innerText||n.getAttribute('aria-label')||n.title||n.value||n.querySelector('img')?.alt||'').trim()}))
          .filter(x=>x.label);
        const key=norm(target);
        if(!key) return {error:'操作対象を指定してください'};
        let matches=rows.filter(x=>norm(x.label)===key);
        if(!matches.length) matches=rows.filter(x=>norm(x.label).includes(key));
        if(!matches.length) return {error:'対象が見つかりません。ページ内の表記を指定してください。'};
        const {n,label}=matches[0];
        if(matches.length>1 && !(n.href && matches.every(x=>x.n.href===n.href)))return {error:'候補が複数あります。画面で選択してください。'};
        if (n instanceof HTMLAnchorElement && n.protocol==='https:' && !n.hasAttribute('download') && !n.getAttribute('href').startsWith('#'))
            return {url:n.href,label};
        if(perform && label===target){n.click();return {clicked:label};}
        return {button:label};
        """,arguments:["target":target,"perform":perform],in:nil,contentWorld:.defaultClient)
        return value as? [String:String] ?? ["error":"ページを操作できませんでした"]
    }
    func move(_ direction:String) async throws -> Bool {
        let result=try await page.callAsyncJavaScript("""
        const root=document.scrollingElement;
        const el=root.scrollHeight>root.clientHeight+2 ? root :
          [...document.querySelectorAll('main,section,div')].filter(x=>x.clientHeight>100 && x.scrollHeight>x.clientHeight && /auto|scroll/.test(getComputedStyle(x).overflowY))
            .sort((a,b)=>b.clientHeight-a.clientHeight)[0];
        if(!el)return false;
        const y=el.scrollTop;
        const step=el.clientHeight*0.8;
        el.scrollTo({top:direction==='top'?0:direction==='bottom'?el.scrollHeight:y+(direction==='up'?-step:step),behavior:'instant'});
        return el.scrollTop!==y
        """,arguments:["direction":direction],in:nil,contentWorld:.defaultClient)
        return result as? Bool ?? false
    }
}
