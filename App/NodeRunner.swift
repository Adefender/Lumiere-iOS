import Foundation

/// Starts Node.js once: nodejs-project/main.js serves the web UI on :11480 and Stremio's streaming server on :11470.
enum NodeRunner {
    static let webUi = URL(string: "http://127.0.0.1:11480/")!
    static let streamingServer = "http://127.0.0.1:11470/"
    static let streamingServerSettings = URL(string: "http://127.0.0.1:11470/settings")!
    private static var started = false

    static func start() {
        guard !started else { return }
        started = true
        guard let project = Bundle.main.url(forResource: "nodejs-project", withExtension: nil) else {
            Log.write("nodejs-project is missing from the app")
            return
        }
        // The streaming server's cache can be downloaded again; it doesn't belong in a backup.
        var data = Log.folder.appendingPathComponent("node", isDirectory: true)
        try? FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? data.setResourceValues(values)
        let cache = FileManager.default.temporaryDirectory.path
        setenv("HOME", data.path, 1)
        setenv("TMPDIR", cache, 1)

        // iOS doesn't let apps compile code while they run, hence no JIT.
        let arguments = ["node", "--jitless", project.appendingPathComponent("main.js").path, data.path, cache, ServerFile.path.path]
        let thread = Thread {
            let code = NodeEngine.run(withArguments: arguments)
            Log.write("Node ended with code \(code)")
        }
        thread.name = "node"
        thread.stackSize = 16 * 1024 * 1024
        thread.start()
        Task.detached { await ServerFile.ensure() }
    }

    static func answers(_ url: URL) async -> Bool {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.timeoutInterval = 2
        guard let (_, response) = try? await URLSession.shared.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 200
    }
}
