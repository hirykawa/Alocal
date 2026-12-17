import SwiftUI
import CryptoKit

struct UpdateProgress:Sendable {
    let received:Int64
    let total:Int64
    var fraction:Double? {
        guard total>0 else{return nil}
        return min(1,max(0,Double(received)/Double(total)))
    }
    var label:String {
        func size(_ bytes:Int64)->String {
            ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file)
        }
        guard let fraction else{return size(received)+" 受信済み"}
        return "\(Int(fraction*100))%　"+size(received)+" / "+size(total)
    }
}

struct Release: Decodable {
    let version, digest, signature: String
    enum Failure: Error { case invalid, network, incompatible, install }

    static func verified(_ data: Data) throws -> Release {
        let release = try JSONDecoder().decode(Self.self, from: data)
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: "3449WueMXVVbsiZ9ERXKiaTnRYl6czmX1wAeE65Z9Mg=")!)
        guard release.version.range(of: #"^[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}\z"#, options:.regularExpression) != nil,
              let sig = Data(base64Encoded:release.signature),
              key.isValidSignature(sig, for:Data("Alocal-arm64:\(release.version):\(release.digest)".utf8))
        else { throw Failure.invalid }
        return release
    }

    static let base = "https://github.com/hirykawa/Alocal/releases/"
    static func latest() async throws -> Release {
        var request = URLRequest(url:URL(string:base+"latest/download/Alocal-update.json?check="+UUID().uuidString)!)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 30
        let (data,response) = try await URLSession.shared.data(for:request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.network }
        return try verified(data)
    }

    func newer(than current:String) -> Bool {
        version.compare(current,options:.numeric) == .orderedDescending
    }

    func download(progress:@escaping @Sendable (UpdateProgress)->Void = {_ in}) async throws -> URL {
        let url = URL(string:Self.base+"download/v\(version)/Alocal-\(version)-macOS-arm64.zip")!
        let session=URLSession(configuration:.ephemeral)
        defer {session.finishTasksAndInvalidate()}
        // The completion handler must move the temporary file before returning.
        let (stream,sink)=AsyncThrowingStream.makeStream(of:URL.self)
        let destination=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let task=session.downloadTask(with:url){file,response,error in
            do {
                if let error {throw error}
                guard let file,(response as? HTTPURLResponse)?.statusCode==200 else{throw Failure.network}
                try FileManager.default.moveItem(at:file,to:destination)
                if case .terminated=sink.yield(destination){try? FileManager.default.removeItem(at:destination)}
                sink.finish()
            }catch{sink.finish(throwing:error)}
        }
        let observation=task.observe(\.countOfBytesReceived){task,_ in
            progress(UpdateProgress(received:task.countOfBytesReceived,total:task.countOfBytesExpectedToReceive))
        }
        defer{observation.invalidate()}
        task.resume()
        return try await withTaskCancellationHandler(operation:{
            for try await file in stream {return file}
            throw CancellationError()
        },onCancel:{task.cancel()})
    }

    static func info(_ app:URL) throws -> [String:Any] {
        let data = try Data(contentsOf:app.appendingPathComponent("Contents/Info.plist"))
        guard let dict = try PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any],
              dict["CFBundleIdentifier"] as? String == "io.github.hirykawa.Alocal" else {throw Failure.invalid}
        return dict
    }

    func install(_ archive:URL, over app:URL) throws {
        let actual = SHA256.hash(data:try Data(contentsOf:archive,options:.mappedIfSafe))
        guard Data(actual).base64EncodedString() == digest else {throw Failure.invalid}
        let fm = FileManager.default
        let temp = app.deletingLastPathComponent().appendingPathComponent(".alocal-\(UUID())")
        try fm.createDirectory(at:temp,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {try? fm.removeItem(at:temp)}
        func run(_ command:String,_ args:[String]) throws {
            let p = Process()
            p.executableURL = URL(fileURLWithPath:command)
            p.arguments = args
            p.standardError = FileHandle.nullDevice
            try p.run()
            p.waitUntilExit()
            guard p.terminationStatus == 0 else {throw Failure.invalid}
        }
        try run("/usr/bin/ditto",["-xk",archive.path,temp.path])
        let candidate = temp.appendingPathComponent("Alocal.app")
        let info = try Self.info(candidate)
        let host = ProcessInfo.processInfo.operatingSystemVersion
        guard info["CFBundleShortVersionString"] as? String == version,
              let minOS = info["LSMinimumSystemVersion"] as? String,
              minOS.compare("\(host.majorVersion).\(host.minorVersion).\(host.patchVersion)",options:.numeric) != .orderedDescending
        else {throw Failure.incompatible}
        try run("/usr/bin/codesign",["--verify","--deep","--strict",candidate.path])
        try Task.checkCancellation()
        guard let current = try Self.info(app)["CFBundleShortVersionString"] as? String,
              newer(than:current), renamex_np(candidate.path,app.path,UInt32(RENAME_SWAP)) == 0
        else {throw Failure.install}
    }
}

@MainActor final class Updates:ObservableObject {
    @Published var status = "更新を確認"
    @Published var checking = false
    @Published var installed = false
    @Published var progress:UpdateProgress?
    @Published var showBanner=false
    private var job: Task<Void,Never>?
    let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0"
    func check() {
        guard !checking, !installed else {return}
        let app = Bundle.main.bundleURL
        let parent = app.deletingLastPathComponent().standardizedFileURL.path
        guard ["/Applications",NSHomeDirectory()+"/Applications"].contains(parent) else {
            status = "更新にはアプリケーションへ移動してください"
            return
        }
        showBanner=false
        checking = true
        status = "更新を確認中…"
        job = Task {
            defer {checking=false;progress=nil}
            do {
                let next = try await Release.latest()
                guard next.newer(than:version) else {status = "最新版です（\(version)）";return}
                try Task.checkCancellation()
                showBanner=true
                status = "Alocal \(next.version) をダウンロード中"
                progress=UpdateProgress(received:0,total:-1)
                let (stream,sink)=AsyncStream.makeStream(of:UpdateProgress.self,bufferingPolicy:.bufferingNewest(1))
                let display=Task { @MainActor in
                    for await sample in stream {
                        guard !Task.isCancelled else{return}
                        progress=sample
                        try? await Task.sleep(for:.milliseconds(80))
                    }
                }
                let archive:URL
                do {
                    defer {sink.finish();display.cancel();progress=nil}
                    archive=try await next.download{sink.yield($0)}
                }
                defer {try? FileManager.default.removeItem(at:archive)}
                try Task.checkCancellation()
                status = "更新を検証中…"
                let work = Task.detached(priority:.utility) {try next.install(archive,over:app)}
                try await withTaskCancellationHandler(operation:{try await work.value},onCancel:{work.cancel()})
                installed = true
                status = "現在 v\(version)　→　次回起動時 v\(next.version)"
            } catch {
                if Task.isCancelled {showBanner=false}
                status = Task.isCancelled ? "更新を確認" : "更新できませんでした（再試行）"
            }
        }
    }
    func cancel() {job?.cancel()}
}

struct UpdateBanner:View {
    @ObservedObject var updates:Updates
    var body:some View {
        if updates.showBanner {
            VStack(spacing:6){
                HStack(spacing:8){
                    if updates.checking && updates.progress==nil {
                        ProgressView().controlSize(.small)
                    }else{
                        Image(systemName:updates.checking ? "arrow.down.circle":updates.installed ? "checkmark.circle":"exclamationmark.triangle")
                    }
                    Text(updates.status).fontWeight(.medium)
                    Spacer(minLength:4)
                    if let progress=updates.progress {
                        Text(progress.label).monospacedDigit()
                    }else if !updates.checking {
                        if !updates.installed {Button("再試行"){updates.check()}}
                        Button{updates.showBanner=false}label:{Image(systemName:"xmark")}.buttonStyle(.plain).help("閉じる")
                    }
                }
                if let progress=updates.progress {
                    ProgressView(value:progress.fraction).progressViewStyle(.linear)
                        .accessibilityLabel("更新のダウンロード").accessibilityValue(progress.label)
                }
            }.font(.callout).padding(.horizontal,18).padding(.vertical,10).background(.bar)
            Divider()
        }
    }
}
