import SwiftUI

struct SavedAgent:Identifiable,Codable,Equatable {
    var id=UUID()
    var name=""
    var profile=AgentProfile(enabled:true)
    var previousPrompt:String? // Bundled migration metadata only
    var summary:String {profile.transform != nil ? "ローカル変換":profile.enabled ? (profile.count==0 ? "自動":String(profile.count)+" 手順"):"指示のみ"}
    var icon:String {
        switch profile.transform {
        case "mail": return "envelope"
        case "mask": return "eye.slash"
        case "summary": return "text.alignleft"
        case "slack": return "number"
        default: return "person.crop.circle"
        }
    }
    func copy()->SavedAgent {SavedAgent(name:String(name.prefix(34))+" のコピー",profile:profile)}
}

@MainActor final class AgentLibrary:ObservableObject {
    @Published private(set) var items:[SavedAgent]=[]
    @Published private(set) var error=""
    private let defaults:UserDefaults
    private let key="savedAgents.v1"
    init(defaults:UserDefaults = .standard) {
        self.defaults=defaults
        if let data=defaults.data(forKey:key){
            do {items=try JSONDecoder().decode([SavedAgent].self,from:data)}
            catch {self.error="保存したエージェントを読み込めません。"}
        }else if let data=defaults.data(forKey:"agentTemplate"),
                 let old=try? JSONDecoder().decode(AgentProfile.self,from:data){
            if save(SavedAgent(name:"以前のテンプレート",profile:old)){defaults.removeObject(forKey:"agentTemplate")}
        }
        let marker="installedPresets.v1"
        let upgrading=defaults.bool(forKey:marker)
        let revision="updatedPrompts.v2"
        guard error.isEmpty,!defaults.bool(forKey:revision) else{return}
        #if ALOCAL_TEST
        let file=URL(fileURLWithPath:"windows/presets.json")
        #else
        let file=resources.appendingPathComponent("presets.json")
        #endif
        do {
            let presets=try JSONDecoder().decode([SavedAgent].self,from:Data(contentsOf:file))
            var next=items
            for var agent in presets {
                if let index=next.firstIndex(where:{$0.id==agent.id}){
                    if next[index].profile.transform==agent.profile.transform,
                       next[index].profile.prompt==agent.previousPrompt {
                        next[index].profile.prompt=agent.profile.prompt
                    }
                    continue
                }
                guard !upgrading else{continue}
                agent.previousPrompt=nil
                let base=agent.name
                var suffix=1
                while next.contains(where:{$0.name.localizedCaseInsensitiveCompare(agent.name) == .orderedSame}){
                    agent.name=base+"（標準 "+String(suffix)+"）"
                    suffix+=1
                }
                next.append(agent)
            }
            if next==items || write(next){
                defaults.set(true,forKey:marker)
                defaults.set(true,forKey:revision)
            }
        } catch {self.error="標準エージェントを読み込めません。"}
    }
    func issue(_ entry:SavedAgent)->String? {
        let name=entry.name.trimmingCharacters(in:.whitespacesAndNewlines)
        if name.isEmpty {return "名前を入力してください。"}
        if name.count>40 {return "名前は40文字以内で入力してください。"}
        if items.contains(where:{$0.id != entry.id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame}){
            return "同じ名前のエージェントがあります。"
        }
        return nil
    }
    private func write(_ next:[SavedAgent])->Bool{
        guard error.isEmpty else{return false}
        do {
            defaults.set(try JSONEncoder().encode(next),forKey:key)
            items=next
            return true
        }catch {self.error="エージェントを保存できません。";return false}
    }
    @discardableResult func save(_ entry:SavedAgent)->Bool {
        guard issue(entry)==nil,!entry.profile.invalid else{return false}
        var clean=entry
        clean.name=clean.name.trimmingCharacters(in:.whitespacesAndNewlines)
        clean.profile.name=nil
        var next=items
        if let index=next.firstIndex(where:{$0.id==entry.id}){next[index]=clean}
        else{next.append(clean)}
        return write(next)
    }
    func remove(_ entry:SavedAgent){_ = write(items.filter{$0.id != entry.id})}
}

struct AgentManager:View {
    @ObservedObject var s:Session
    @ObservedObject var library:AgentLibrary
    @Environment(\.dismiss) var dismiss
    @ViewState private var editing:SavedAgent?
    @ViewState private var deleting:SavedAgent?
    @ViewState private var filter=""
    private let accent=Color(red:0.05,green:0.47,blue:0.41)
    private var matches:[SavedAgent]{library.items.filter{filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter)}}
    private func card(_ agent:SavedAgent)->some View{
        VStack(alignment:.leading,spacing:10){
            HStack{
                Image(systemName:agent.icon).font(.title).foregroundStyle(accent)
                Text(verbatim:agent.name).font(.headline).lineLimit(1).help(agent.name)
                Spacer(minLength:2)
                Menu{
                    Button("編集"){editing=agent}
                    Button("複製"){editing=agent.copy()}
                    Button("削除",role:.destructive){deleting=agent}
                }label:{Image(systemName:"ellipsis.circle")}.menuStyle(.borderlessButton).fixedSize().accessibilityLabel(agent.name+" の操作")
            }
            Text(verbatim:agent.profile.prompt.isEmpty ? "システムプロンプト未設定":agent.profile.prompt)
                .font(.callout).foregroundStyle(.secondary).lineLimit(2,reservesSpace:true)
            HStack{
                Text(agent.summary).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("編集"){editing=agent}.buttonStyle(.link)
                Button("会話を開始"){s.startAgent(agent);dismiss()}.buttonStyle(.borderedProminent)
            }
        }.padding(15).background(.background,in:RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).stroke(.quaternary))
    }
    var body:some View{
        VStack(alignment:.leading,spacing:16){
            HStack{
                Text("エージェント").font(.title.bold())
                Spacer()
                if s.profile.configured {
                    Button("今の会話の設定から作成"){editing=SavedAgent(profile:s.profile)}
                }
                Button{editing=SavedAgent()}label:{Label("新規作成",systemImage:"plus")}.buttonStyle(.borderedProminent)
            }
            if !library.error.isEmpty {Text(library.error).foregroundStyle(.red)}
            if library.items.isEmpty{
                Spacer()
                VStack(spacing:12){
                    Image(systemName:"person.2").font(.system(size:38)).foregroundStyle(accent)
                    Text("最初のエージェントを作成").font(.title3.bold())
                    Text("役割や手順を分けて保存し、使いたいときに会話を始められます。").foregroundStyle(.secondary)
                    Button("エージェントを作成"){editing=SavedAgent()}.controlSize(.large)
                }.frame(maxWidth:.infinity)
                Spacer()
            }else{
                TextField("名前で検索",text:$filter).textFieldStyle(.roundedBorder)
                ScrollView{
                    LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:12){
                        ForEach(matches){entry in card(entry)}
                    }.padding(2)
                    if matches.isEmpty {Text("一致するエージェントはありません。").foregroundStyle(.secondary)}
                }
            }
            Divider()
            HStack{
                Text("このMacに保存されます。変更は次に始める会話から反映されます。").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("閉じる"){dismiss()}.keyboardShortcut(.cancelAction)
            }
        }.padding(22).frame(width:680,height:490).tint(accent)
        .sheet(item:$editing){item in
            AgentEditor(library:library,entry:item){filter=""}
        }
        .alert("「"+(deleting?.name ?? "")+"」を削除しますか？",isPresented:Binding(get:{deleting != nil},set:{if !$0{deleting=nil}}),presenting:deleting){item in
            Button("キャンセル",role:.cancel){}
            Button("削除",role:.destructive){library.remove(item)}
        }message:{_ in Text("保存した設定を削除します。開始済みの会話には影響しません。")}
    }
}

struct AgentEditor:View {
    @ObservedObject var library:AgentLibrary
    @ViewState var entry:SavedAgent
    let onSave:()->Void
    @Environment(\.dismiss) var dismiss
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            Text(library.items.contains{$0.id==entry.id} ? "エージェントを編集":"新しいエージェント").font(.title2.bold())
            HStack{
                Text("名前").bold()
                TextField("例　文章校正",text:$entry.name).textFieldStyle(.roundedBorder)
            }
            ProfileFields(value:$entry.profile)
            HStack{
                if !entry.name.isEmpty,let issue=library.issue(entry){Text(issue).foregroundStyle(.red)}
                else{Text("機密情報やAPIキーは入力しないでください。").foregroundStyle(.secondary)}
                Spacer()
                Button("キャンセル"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){if library.save(entry){onSave();dismiss()}}.buttonStyle(.borderedProminent)
                    .disabled(library.issue(entry) != nil || entry.profile.invalid || !library.error.isEmpty)
            }
        }.padding(22).frame(width:570).interactiveDismissDisabled()
    }
}
