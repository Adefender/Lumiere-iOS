import Foundation

/// Everything the app, Node and mpv print goes to one file, which a tester can share by shaking the phone.
enum Log {
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    static let file = folder.appendingPathComponent("lumiere.log")
    static let previous = folder.appendingPathComponent("lumiere-previous.log")

    private static let time: DateFormatter = {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "HH:mm:ss.SSS"
        return format
    }()

    static func start() {
        let files = FileManager.default
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        // The last run is kept, as it tells why the app closed.
        try? files.removeItem(at: previous)
        try? files.moveItem(at: file, to: previous)
        freopen(file.path, "a", stdout)
        freopen(file.path, "a", stderr)
        setvbuf(stdout, nil, _IOLBF, 0)
        setvbuf(stderr, nil, _IOLBF, 0)
    }

    static func write(_ text: String) {
        print("[app \(time.string(from: Date()))] \(text)")
    }

    /// Both logs without what is private: addresses keep only their host, as add-on and debrid keys are part of them.
    static func export() -> URL? {
        var text = ""
        for url in [previous, file] {
            guard let data = try? Data(contentsOf: url) else { continue }
            text += "===== \(url.lastPathComponent)\n" + String(decoding: data.suffix(400_000), as: UTF8.self) + "\n"
        }
        let target = FileManager.default.temporaryDirectory.appendingPathComponent("lumiere-log.txt")
        do {
            try redact(text).write(to: target, atomically: true, encoding: .utf8)
            return target
        } catch {
            return nil
        }
    }

    static func redact(_ text: String) -> String {
        var result = text
        for (pattern, replacement) in [
            (#"([a-z][a-z0-9+.-]*://)(?:[^\s/@"']*@)?([^\s/"'?#]+)[^\s"']*"#, "$1$2/…"),
            (#"magnet:[^\s"']+"#, "magnet:…"),
            (#"[A-Za-z][a-z]*%3A%2F%2F[^\s"']+"#, "…"),
            (#"\b[0-9a-fA-F]{40}\b"#, "…"),
            (#"[\w.+-]+@[\w-]+\.[\w.]+"#, "…@…"),
        ] {
            result = result.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        return result
    }
}
