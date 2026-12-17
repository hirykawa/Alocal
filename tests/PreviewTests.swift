import WebKit

@main struct PreviewTests {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let guardObject = LocalPreview.Guard()
        for enabled in [true,false] {
            let view = LocalPreview.renderer(guardObject,enabled:enabled)
            view.frame=NSRect(x:0,y:0,width:400,height:400)
            let probe = """
            <button onclick="this.innerText=String(6*7)">start</button>
            <script>
            const button=document.querySelector("button");
            button.click();
            let isolated=false;
            try { parent.document.title='changed' }catch{ isolated=true }
            async function blocked(url){
              try{await fetch(url);return false}catch{return true}
            }
            Promise.all([blocked("https://example.invalid/"),blocked("file:///tmp/Alocal-preview-test")]).then(async values=>{
              const frame=await new Promise(resolve=>resolve(window.parent));
              frame.postMessage([button.innerText,isolated,...values,typeof RTCPeerConnection].join("|"),"*")
            })
            </script>
            """
            let html=LocalPreview.document(probe,enabled:enabled).replacingOccurrences(of:"<iframe title=",with:"<script>onmessage=e=>document.title=e.data</script><iframe title=")
            view.loadHTMLString(html,baseURL:nil)
            for _ in 0..<100 {
                try await Task.sleep(for:.milliseconds(50))
                if enabled && view.title?.hasPrefix("42|")==true {break}
                if !enabled && !view.isLoading {break}
            }
            print("JavaScript",enabled,view.title ?? "no script report")
            if enabled {
                guard view.title=="42|true|true|true|undefined" else{exit(1)}
            }else{
                guard (view.title ?? "").isEmpty else{exit(1)}
            }
        }
    }
}
