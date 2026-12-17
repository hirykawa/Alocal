import SwiftUI
typealias ViewState<T> = SwiftUI.State<T>

struct RemoteTool: Codable, Hashable {
    var name:String
    var description:String
    var schema:String
}
struct Connection: Codable, Identifiable, Equatable {
    var id=UUID()
    var enabled=true
    var kind="api"
    var name=""
    var url=""
    var method="GET"
    var description=""
    var schema=#"{"type":"object","properties":{},"additionalProperties":false}"#
    var args=""
    var remote=""
    var secret=""
    var auth="bearer"
    var envName="API_KEY"
    var label:String {kind=="api" ? method : (kind=="stdio" ? "MCP · stdio":"MCP · HTTP")}
    var addressValid:Bool {
        if kind=="stdio" {return url.hasPrefix("/") && FileManager.default.isExecutableFile(atPath:url)}
        guard let parsed=URLComponents(string:url), let host=parsed.host,!host.isEmpty,parsed.user==nil,parsed.password==nil,parsed.fragment==nil else{return false}
        return parsed.scheme=="https" || (parsed.scheme=="http" && ["localhost","127.0.0.1","::1","[::1]"].contains(host))
    }
    var issue:String? {
        if !addressValid {return kind=="stdio" ? "実行ファイルの絶対パスを指定してください。":"HTTPS または localhost の URL を指定してください。"}
        if kind != "api" && remote.isEmpty {return "一覧から MCP ツールを選択してください。"}
        if name.range(of:"^[A-Za-z][A-Za-z0-9_]{0,47}$",options:.regularExpression)==nil || ["ls","read","write","edit","current_datetime","terminal"].contains(name){return "名前は英字で始まる48文字以内の半角英数字と _ を使ってください。予約名は使えません。"}
        if description.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{return "モデルがツールを選べるよう、用途を記入してください。"}
        guard let json=try? JSONSerialization.jsonObject(with:Data(schema.utf8)) as? [String:Any],json["type"] as? String=="object",schema.utf8.count<=32000 else{return "入力は type が object の JSON Schema にしてください。"}
        return nil
    }
}
struct Preferences:Codable,Equatable {
    var prompt=""
    var outputLimit:Int?
    var terminal=true
    var approvedCommands:[String]?
    var connections=[Connection]()
    static func load()->Preferences {
        guard let data=UserDefaults.standard.data(forKey:"AlocalSettings"),let stored=try? JSONDecoder().decode(Preferences.self,from:data) else{return Preferences()}
        return stored
    }
    func save(){
        var copy=self
        for i in copy.connections.indices {
            if !copy.connections[i].secret.isEmpty {copy.connections[i].enabled=false}
            copy.connections[i].secret=""
        }
        UserDefaults.standard.set(try? JSONEncoder().encode(copy),forKey:"AlocalSettings")
    }
}
extension Encodable {
    var dictionary:[String:Any] {
        guard let data=try? JSONEncoder().encode(self),let obj=try? JSONSerialization.jsonObject(with:data) as? [String:Any] else{return [:]}
        return obj
    }
}
struct PreferencesView:View {
    @ObservedObject var s:Session
    @ViewState var value:Preferences
    @ViewState private var editing:Connection?
    @ViewState var tab=0
    @Environment(\.dismiss) var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text("設定").font(.title2.bold())
                Spacer()
                Picker("",selection:$tab) {
                    Text("システムプロンプト").tag(0)
                    Text("ツール・連携").tag(1)
                    Text("コマンド").tag(2)
                }.pickerStyle(.segmented).frame(width:420)
            }
            if tab==0 {
                Text("すべての会話で Pi に守ってほしいことを書きます。空欄で独自の指示を解除します。").foregroundStyle(.secondary)
                TextEditor(text:$value.prompt).font(.body).padding(8).scrollContentBackground(.hidden)
                    .background(.background,in:RoundedRectangle(cornerRadius:10))
                    .overlay(RoundedRectangle(cornerRadius:10).stroke(.quaternary))
                    .accessibilityLabel("システムプロンプト")
                HStack {
                    Button("例を挿入"){value.prompt="日本語で、結論から簡潔に答えてください。根拠が分からないときは推測せずに伝えてください。"}.disabled(!value.prompt.isEmpty)
                    Button("クリア"){value.prompt=""}
                    Spacer()
                    Text("\(value.prompt.count) / 3000").foregroundStyle(value.prompt.count>3000 ? Color.red:Color.secondary)
                }
                HStack {
                    Text("1回の出力上限")
                    Spacer()
                    Picker("出力上限",selection:Binding(get:{value.outputLimit ?? 8192},set:{value.outputLimit=$0})) {
                        Text("4,096").tag(4096)
                        Text("8,192（標準）").tag(8192)
                        Text("16,384").tag(16384)
                    }.labelsHidden().pickerStyle(.segmented).frame(width:300)
                    Text("トークン")
                }
                Text("推論は最大1,024トークン。長い回答で上限に達したら、続きを生成できます。").font(.caption).foregroundStyle(.secondary)
            } else if tab==2 {
                CommandSettings(value:$value)
            } else {
                Toggle(isOn:$value.terminal) {
                    Label("ターミナル",systemImage:"terminal").font(.headline)
                    Text("日時は固定の /bin/date で取得します。確認の有無は「コマンド」で設定できます。選択フォルダ外にもアクセスできます。").font(.callout).foregroundStyle(.secondary)
                }.toggleStyle(.switch)
                Divider()
                HStack {
                    Text("外部ツール").font(.headline)
                    Spacer()
                    Button("＋ API"){editing=Connection()}
                    Button("＋ MCP"){var c=Connection();c.kind="http";editing=c}
                }
                if value.connections.isEmpty {
                    VStack(spacing:10){
                        Image(systemName:"point.3.connected.trianglepath.dotted").font(.largeTitle)
                        Text("まだ連携先がありません").font(.headline)
                        Text("HTTP API や MCP サーバーのツールを追加できます。")
                    }.foregroundStyle(.secondary).frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    List {
                        ForEach($value.connections) { $c in
                            HStack {
                                Toggle("",isOn:$c.enabled).labelsHidden().toggleStyle(.switch)
                                VStack(alignment:.leading){
                                    Text(c.name).bold()
                                    Text(c.label+"  ·  "+c.description).lineLimit(1).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("編集"){editing=c}
                                Button{let id=c.id;value.connections.removeAll{$0.id==id}}label:{Image(systemName:"trash")}.help("削除")
                            }.padding(.vertical,4)
                        }
                    }.listStyle(.inset)
                }
                Text("呼び出しごとに送信先と引数を確認します。認証情報を入力した連携は、次回起動時にオフになります。").font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Text("プロンプトだけの変更は、今の会話に反映されます。").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("キャンセル"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){
                    if value != s.settings {
                        var previous=s.settings
                        previous.prompt=value.prompt
                        value.save()
                        s.settings=value
                        if previous != value {s.newChat(in:s.folder,keepDraft:true)}
                    }
                    dismiss()
                }.buttonStyle(.borderedProminent).disabled(value.prompt.count>3000)
            }
        }.padding(24).frame(width:625,height:490)
        .sheet(item:$editing){item in
            ConnectionView(s:s,c:item,names:value.connections.filter{$0.id != item.id}.map(\.name)){updated in
                if let i=value.connections.firstIndex(where:{$0.id==updated.id}){value.connections[i]=updated}
                else {value.connections.append(updated)}
            }
        }
    }
}

struct ConnectionView:View {
    @ObservedObject var s:Session
    @ViewState var c:Connection
    let names:[String]
    let commit:(Connection)->Void
    @Environment(\.dismiss) var dismiss
    @ViewState private var confirm=false
    var issue:String? { c.issue ?? (names.contains(c.name) ? "同じツール名が使われています。":nil) }
    func clearRemote(){
        if c.kind != "api" {s.available=[];s.discoveryError="";c.remote=""}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(c.kind=="api" ? "HTTP API":"MCP サーバー").font(.title2.bold())
            ScrollView {
                VStack(alignment:.leading,spacing:12){
                    if c.kind != "api" {
                        Picker("接続方式",selection:$c.kind){
                            Text("Streamable HTTP").tag("http")
                            Text("標準入出力（stdio）").tag("stdio")
                        }.pickerStyle(.segmented).onChange(of:c.kind){_,_ in c.url="";c.secret="";clearRemote()}
                    }
                    HStack{
                        if c.kind=="api" {Picker("",selection:$c.method){Text("GET").tag("GET"); Text("POST").tag("POST")}.labelsHidden().frame(width:85)}
                        TextField(c.kind=="stdio" ? "/絶対パス/実行ファイル":"https://example.com/…",text:$c.url).onChange(of:c.url){_,_ in clearRemote()}
                    }
                    if c.kind=="stdio" {
                        Text("起動引数（1行につき1つ、シェルの引用符は不要）").font(.callout)
                        TextEditor(text:$c.args).font(.body.monospaced()).frame(height:58).onChange(of:c.args){_,_ in clearRemote()}
                    }
                    HStack{
                        if c.kind=="stdio" {Text("環境変数").font(.callout);TextField("API_KEY",text:$c.envName).frame(width:130)}
                        else {Picker("",selection:$c.auth){Text("Bearer").tag("bearer");Text("X-API-Key").tag("key")}.labelsHidden().frame(width:130)}
                        SecureField("任意 · この起動中のみ保持",text:$c.secret)
                    }
                    Text("URL・引数・説明はMacに保存されます。秘密情報は上の認証欄にのみ入力してください。").font(.caption).foregroundStyle(.secondary)
                    if c.kind != "api" {
                        HStack{
                            Button(s.discovering ? "接続中…":"ツール一覧を取得"){confirm=true}.disabled(!c.addressValid || s.discovering)
                            if !s.available.isEmpty {
                                Picker("使用するツール",selection:$c.remote){
                                    Text("選択してください").tag("")
                                    ForEach(s.available,id:\.name){t in Text(t.name).tag(t.name)}
                                }.onChange(of:c.remote){_,v in
                                    if let t=s.available.first(where:{$0.name==v}){
                                        c.schema=t.schema;c.description=t.description
                                        c.name="mcp_"+String(t.name.prefix(44)).replacingOccurrences(of:"[^a-zA-Z0-9_]",with:"_",options:.regularExpression)
                                    }
                                }
                            }else if !c.remote.isEmpty {Text(c.remote)}
                        }
                        if !s.discoveryError.isEmpty {Text(s.discoveryError).foregroundStyle(.orange)}
                    }
                    Divider()
                    Text("ツール名").bold()
                    TextField("例：get_weather",text:$c.name)
                    Text("用途・呼び出す条件").bold()
                    TextField("例：指定された都市の現在の天気を取得する",text:$c.description,axis:.vertical).lineLimit(2...4)
                    if c.kind=="api" {
                        HStack{
                            Text("入力引数（JSON Schema）").bold()
                            Spacer()
                            Button("引数の例"){c.schema=#"{"type":"object","properties":{"city":{"type":"string","description":"都市名"}},"required":["city"],"additionalProperties":false}"#}
                        }
                        TextEditor(text:$c.schema).font(.body.monospaced()).frame(height:82)
                        Text(c.method=="GET" ? "引数をクエリに追加します。固定URLの場合は初期値のまま使えます。":"引数を JSON 本文として送信します。").font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(4).textFieldStyle(.roundedBorder).disabled(s.discovering)
            }
            HStack{
                if let issue {Text(issue).font(.caption).foregroundStyle(.secondary)}
                Spacer()
                Button("キャンセル"){dismiss()}.keyboardShortcut(.cancelAction).disabled(s.discovering)
                Button("反映"){commit(c);dismiss()}.buttonStyle(.borderedProminent).disabled(issue != nil || s.discovering)
            }
        }.padding(22).frame(width:580,height:565)
        .interactiveDismissDisabled(s.discovering)
        .onAppear{s.available=[];s.discoveryError=""}
        .alert(c.kind=="stdio" ? "このプログラムを起動しますか？":"サーバーに接続しますか？",isPresented:$confirm){
            Button("キャンセル",role:.cancel){}
            Button("一覧を取得"){
                clearRemote()
                s.discovering=true
                s.send(["action":"discover","connection":c.dictionary])
            }
        }message:{
            Text(c.kind=="stdio" ? "Macのユーザー権限で実行します。信頼するプログラムだけ指定してください。\n"+c.url+"\n"+c.args : "次の接続先からツール一覧を取得します。\n"+c.url)
        }
    }
}

struct CommandSettings:View {
    @Binding var value:Preferences
    private let commands = ["curl","pwd","sw_vers","df -h /","whoami","uname -m"]
    private var approved:[String] {value.approvedCommands ?? []}

    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(value.terminal ? "コマンドを選んで確認方法を変更できます。" : "ターミナルがオフです。「ツール・連携」で有効にできます。")
                .foregroundStyle(.secondary)
            HStack(alignment:.top,spacing:12) {
                column(true)
                column(false)
            }
            Text("curl は HTTPS の取得（GET・HEAD）が対象です。確認なしにすると、URL と検索内容が外部に送信されます。")
            Text("未登録のコマンド、ファイル送信・保存、パイプなどは毎回確認します。日時の固定取得は確認不要です。")
                .foregroundStyle(.secondary)
        }.font(.callout)
    }

    private func column(_ automatic:Bool)->some View {
        VStack(alignment:.leading,spacing:8) {
            Label(automatic ? "確認なし":"実行前に確認",systemImage:automatic ? "bolt":"hand.raised").font(.headline)
            Divider()
            let items = commands.filter { approved.contains($0)==automatic }
            if items.isEmpty { Text("登録なし").foregroundStyle(.secondary) }
            ForEach(items,id:\.self) { command in
                Button {
                    value.approvedCommands = automatic ? approved.filter{$0 != command} : approved + [command]
                } label:{
                    HStack {
                        if !automatic { Image(systemName:"arrow.left.circle").foregroundStyle(Color.accentColor) }
                        Text(verbatim:command).monospaced()
                        Spacer()
                        if automatic { Image(systemName:"arrow.right.circle").foregroundStyle(Color.accentColor) }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(automatic ? "実行前に確認に移動":"確認なしに移動")
            }
            Spacer(minLength:0)
        }.padding(12).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
         .background(.background,in:RoundedRectangle(cornerRadius:10))
    }
}
