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
        print("Composer return, newline, marked text, focus and modifiers OK")
    }
}
