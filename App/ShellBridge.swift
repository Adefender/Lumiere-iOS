import WebKit

/// The messages of stremio-shell-ng, which the web UI expects from a desktop shell (see its useShell.ts).
/// nodejs-project/ios-shell.js passes them on.
final class ShellBridge: NSObject, WKScriptMessageHandler {
    private enum Kind { static let signal = 1, initialize = 3, invoke = 6 }

    weak var webView: WKWebView?
    /// A method the page calls, with its arguments. Called on the main thread.
    var onMethod: (String, [Any]) -> Void = { _, _ in }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let text = message.body as? String,
              let event = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return }
        switch event["type"] as? Int {
        case Kind.initialize: sendInit()
        case Kind.invoke:
            guard let args = event["args"] as? [Any], let method = args.first as? String else { return }
            onMethod(method, Array(args.dropFirst()))
        default: break
        }
    }

    private func sendInit() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let properties = [
            "shellVersion": "\(version)-ios",
            "streamingServerUrl": NodeRunner.streamingServer,
            "gpuVideoProcessing": "false",
            "nativeAssSubtitles": "false",
            "cacheDirectoryPicker": "false",
            "nativeInterfaceScale": "false",
            "audioPassthrough": "false",
            "pictureInPicture": "false",
        ].map { [0, $0.key, 0, $0.value] as [Any] }
        send(["id": 0, "type": Kind.initialize, "data": ["transport": ["properties": properties]]])
    }

    func signal(_ name: String, _ data: Any?) {
        send(["id": 0, "type": Kind.signal, "args": [name, data ?? NSNull()]])
    }

    private func send(_ message: [String: Any]) {
        guard JSONSerialization.isValidJSONObject(message),
              let json = try? JSONSerialization.data(withJSONObject: message) else {
            Log.write("Can't send \(message)")
            return
        }
        let text = String(decoding: json, as: UTF8.self)
        DispatchQueue.main.async { [weak self] in
            self?.webView?.callAsyncJavaScript(
                "window.__shellDispatch && window.__shellDispatch(text)", arguments: ["text": text], in: nil, in: .page, completionHandler: nil)
        }
    }
}
