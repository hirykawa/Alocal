import SwiftUI
import WebKit

// Generated code lives in an opaque-origin frame, with no bridge to Pi or the host.
struct LocalPreview:NSViewRepresentable {
    let source:String
    let javascript:Bool
    final class Guard:NSObject,WKNavigationDelegate,WKUIDelegate {
        var rendered:String?
        func webView(_ view:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping (WKNavigationActionPolicy)->Void){
            let target=action.request.url?.absoluteString
            let local=action.targetFrame != nil && (target=="about:blank" || target=="about:srcdoc")
            decisionHandler(local && action.navigationType == .other && !action.shouldPerformDownload ? .allow:.cancel)
        }
        func webView(_ view:WKWebView,runOpenPanelWith parameters:WKOpenPanelParameters,initiatedByFrame frame:WKFrameInfo,completionHandler:@escaping ([URL]?)->Void){
            completionHandler(nil)
        }
        func webView(_ view:WKWebView,requestMediaCapturePermissionFor origin:WKSecurityOrigin,initiatedByFrame frame:WKFrameInfo,type:WKMediaCaptureType,decisionHandler:@escaping (WKPermissionDecision)->Void){
            decisionHandler(.deny)
        }
    }
    func makeCoordinator()->Guard {Guard()}
    static func renderer(_ delegate:Guard,enabled:Bool)->WKWebView {
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript=enabled
        config.preferences.javaScriptCanOpenWindowsAutomatically=false
        config.allowsAirPlayForMediaPlayback=false
        let restrict = """
        for(const name of ['RTCPeerConnection','webkitRTCPeerConnection','RTCIceGatherer','WebTransport']){
          Object.defineProperty(window,name,{value:undefined,configurable:false,writable:false});
        }
        """
        config.userContentController.addUserScript(WKUserScript(source:restrict,injectionTime:.atDocumentStart,forMainFrameOnly:false))
        let view=WKWebView(frame:.zero,configuration:config)
        view.navigationDelegate=delegate
        view.uiDelegate=delegate
        return view
    }
    func makeNSView(context:Context)->WKWebView {Self.renderer(context.coordinator,enabled:javascript)}
    static func document(_ source:String,enabled:Bool)->String {
        let rules="default-src 'none'; connect-src 'none'; object-src 'none'; worker-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:; base-uri 'none'; form-action 'none'; script-src "+(enabled ? "'unsafe-inline'":"'none'")
        let child="""
        <!doctype html><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="\(rules); frame-src 'none'">
        <meta http-equiv="x-dns-prefetch-control" content="off">
        <style>body{font:16px system-ui;padding:12px;overflow-wrap:anywhere}svg,img{max-width:100%}</style>
        """+source
        let escaped=child.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"\"",with:"&quot;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;")
        return """
        <!doctype html><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="\(rules); frame-src about:">
        <style>html,body,iframe{width:100%;height:100%;margin:0;border:0;display:block}</style>
        <iframe title="成果物" sandbox="\(enabled ? "allow-scripts":"")" srcdoc="\(escaped)"></iframe>
        """
    }
    func updateNSView(_ view:WKWebView,context:Context){
        guard context.coordinator.rendered != source else{return}
        context.coordinator.rendered=source
        view.loadHTMLString(Self.document(source,enabled:javascript),baseURL:nil)
    }
    static func dismantleNSView(_ view:WKWebView,coordinator:Guard){
        view.stopLoading()
        view.loadHTMLString("",baseURL:nil)
    }
}
