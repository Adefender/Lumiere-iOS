import CryptoKit
import Foundation

/// Stremio's streaming server, server.js. It isn't open source, so the app doesn't contain it: it is downloaded from
/// Stremio once, on first use, and only accepted when it is exactly the file this app was made for.
/// nodejs-project/main.js waits for it.
enum ServerFile {
    private static let version = "v4.20.12"
    // Stremio has none for iOS; this one leaves video conversion to the app, which doesn't need any.
    private static let source = URL(string: "https://dl.strem.io/server/\(version)/android/server.js")!
    private static let sha256 = "21f3bee9582fc81582814be7f046444cb9a9bd65836b893ffa55ac0a87eaccee"

    static let path = Log.folder.appendingPathComponent("streaming-server/server-\(version).js")

    /// Tries again until it works.
    static func ensure() async {
        var wait: UInt64 = 5
        while !FileManager.default.fileExists(atPath: path.path) {
            do {
                try await download()
                Log.write("Downloaded server.js \(version)")
            } catch {
                Log.write("Couldn't download server.js: \(error.localizedDescription)")
                try? await Task.sleep(nanoseconds: wait * 1_000_000_000)
                wait = min(wait * 2, 300)
            }
        }
    }

    private static func download() async throws {
        let (data, response) = try await URLSession.shared.data(from: source)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let sum = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard sum == sha256 else { throw URLError(.cannotDecodeContentData) }
        let folder = path.deletingLastPathComponent()
        // Earlier versions aren't needed any more.
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Atomic: Node looks for the file while it is being written.
        try data.write(to: path, options: .atomic)
    }
}
