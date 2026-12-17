import SwiftUI

@main struct ComposerTests {
    @MainActor static func main() {
        _=NSApplication.shared
        let editor=NSTextView(frame:NSRect(x:0,y:0,width:400,height:90))
        var count=0
        var handler=ComposerReturn(focused:true){count+=1}
        func press(_ flags:NSEvent.ModifierFlags=[],key:UInt16=36,repeatKey:Bool=false)->Bool{
            let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,windowNumber:0,context:nil,characters:"\r",charactersIgnoringModifiers:"\r",isARepeat:repeatKey,keyCode:key)!
            return handler.handle(event,editor:editor)==nil
        }
        editor.string="テスト"
        editor.setSelectedRange(NSRange(location:3,length:0))
        precondition(press() && count==1)
        precondition(press(.shift) && editor.string=="テスト\n" && count==1)
        precondition(!press(.command) && !press(.option) && !press(key:0))
        precondition(press(repeatKey:true) && count==1)
        editor.setMarkedText("変換",selectedRange:NSRange(location:2,length:0),replacementRange:NSRange(location:NSNotFound,length:0))
        precondition(editor.hasMarkedText() && !press() && count==1)
        editor.unmarkText()
        precondition(press(.numericPad,key:76) && count==2)
        handler.focused=false
        precondition(!press() && count==2)
        let session=Session()
        session.profile=AgentProfile(enabled:true,prompt:"最初の会話",steps:"確認\n報告")
        let saved=session.current
        session.newChat()
        precondition(!session.profile.configured && session.recent.count==1)
        session.switchTo(saved)
        precondition(session.profile==saved.profile && session.profile.count==2)
        let domain=UUID().uuidString
        let defaults=UserDefaults(suiteName:domain)!
        defer{defaults.removePersistentDomain(forName:domain)}
        defaults.set(Data(#"{"enabled":false,"prompt":"original","steps":""}"#.utf8),forKey:"agentTemplate")
        let library=AgentLibrary(defaults:defaults)
        precondition(library.items.count==5 && library.items[0].profile.prompt=="original")
        let presets=Array(library.items.dropFirst())
        precondition(presets.compactMap{$0.profile.transform}==["mail","mask","summary","slack"])
        precondition(AgentLibrary(defaults:defaults).items==library.items)
        for preset in presets {library.remove(preset)}
        let first=library.items[0]
        var second=first.copy()
        second.profile.prompt="other"
        precondition(library.save(second) && !library.save(SavedAgent(name:second.name)))
        session.startAgent(first)
        let thread=session.current
        session.startAgent(second)
        second.profile.prompt="changed"
        precondition(library.save(second))
        precondition(session.profile.prompt=="other" && session.threadID != thread.id)
        session.switchTo(thread)
        precondition(session.profile.name==first.name && session.profile.prompt=="original")
        library.remove(first)
        precondition(AgentLibrary(defaults:defaults).items==[second])
        library.remove(second)
        precondition(AgentLibrary(defaults:defaults).items.isEmpty)
        print("Agent migration, duplicate, isolation, edit, persistence and delete OK")
        print("Composer return, newline, marked text, focus and modifiers OK")
    }
}
