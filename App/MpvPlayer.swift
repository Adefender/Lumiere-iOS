import Foundation
import Libmpv
import UIKit

/// mpv, driven by the web UI's ShellVideo as on the PC: its commands and properties go straight through,
/// apart from those that make no sense on a phone.
final class MpvPlayer {
    private var mpv: OpaquePointer?
    /// Everything that touches mpv runs here. It may wait for the main thread, so the main thread never waits for it.
    private let queue = DispatchQueue(label: "mpv", qos: .userInitiated)
    private let layer: VideoLayer
    private let signal: (String, Any?) -> Void
    /// Called on the main thread.
    var onPlayingChanged: (Bool) -> Void = { _ in }

    // Used on `queue` only.
    private var loadId = 0
    private var waitingForPicture = false
    private var fileLoaded = false
    private var hasMedia = false
    private var paused = true
    private var pending: [String: Any?] = [:]
    private var flushScheduled = false

    /// Change many times a second; the page only shows seconds.
    private static let frequent: Set<String> = ["time-pos", "demuxer-cache-time", "cache-buffering-state"]
    /// The page chooses these for desktop shells.
    private static let ignored: Set<String> = ["vo", "osc", "input-default-bindings", "input-vo-keyboard", "audio-spdif"]

    init(layer: VideoLayer, signal: @escaping (String, Any?) -> Void) {
        self.layer = layer
        self.signal = signal
        queue.async { self.create() }
    }

    private func create() {
        guard let mpv = mpv_create() else {
            Log.write("mpv_create failed")
            return
        }
        self.mpv = mpv
        check(mpv_request_log_messages(mpv, "warn"), "log")
        var window = Int64(Int(bitPattern: Unmanaged.passUnretained(layer).toOpaque()))
        check(mpv_set_option(mpv, "wid", MPV_FORMAT_INT64, &window), "wid")
        for (name, value) in [
            ("vo", "gpu-next"), ("gpu-api", "vulkan"), ("gpu-context", "moltenvk"), ("hwdec", "videotoolbox"),
            ("video-rotate", "no"), ("idle", "yes"), ("keep-open", "no"), ("volume-max", "200"),
            ("cache", "yes"), ("demuxer-max-bytes", "80MiB"), ("demuxer-max-back-bytes", "20MiB"),
            ("sub-font", "Helvetica Neue"),
            // The page has its own controls and messages.
            ("osd-level", "0"),
        ] {
            check(mpv_set_option_string(mpv, name, value), name)
        }
        #if targetEnvironment(simulator)
        // The simulator's Metal driver crashes when subtitles are uploaded as an overlay; draw them into the picture.
        check(mpv_set_option_string(mpv, "vf", "sub"), "vf")
        #endif
        check(mpv_initialize(mpv), "initialize")
        mpv_set_wakeup_callback(mpv, { context in
            guard let context else { return }
            let player = Unmanaged<MpvPlayer>.fromOpaque(context).takeUnretainedValue()
            player.queue.async { player.readEvents() }
        }, Unmanaged.passUnretained(self).toOpaque())
        mpv_observe_property(mpv, 1, "pause", MPV_FORMAT_NODE)
    }

    // MARK: Requests of the page

    func observe(_ name: String) {
        queue.async {
            guard let mpv = self.mpv else { return }
            self.check(mpv_observe_property(mpv, 0, name, MPV_FORMAT_NODE), "observe \(name)")
        }
    }

    func command(_ arguments: [Any]) {
        let texts = arguments.compactMap(Self.text)
        guard let name = texts.first else { return }
        queue.async {
            if name == "loadfile" {
                self.loadId += 1
                self.hasMedia = true
                self.fileLoaded = false
                self.waitingForPicture = true
                self.signal("mpv-event-video-ready", ["loadId": self.loadId, "ready": false])
            } else if name == "stop" {
                self.hasMedia = false
                self.waitingForPicture = false
            }
            self.run(texts)
            self.reportPlaying()
        }
    }

    func set(_ name: String, _ value: Any?) {
        guard !Self.ignored.contains(name), let value, let text = Self.text(value) else { return }
        // The page asks for the desktop's ways of decoding; on a phone there is one.
        let actual = name == "hwdec" && text != "no" ? "videotoolbox" : text
        queue.async {
            guard let mpv = self.mpv else { return }
            self.check(mpv_set_property_string(mpv, name, actual), "\(name)=\(actual)")
        }
    }

    // MARK: Requests of the app

    func pause() { set("pause", true) }

    func togglePause() { command(["cycle", "pause"]) }

    func seek(by seconds: Int) { command(["seek", seconds, "relative"]) }

    /// iOS takes the graphics hardware away in the background; mpv must not draw then.
    func setPicture(_ on: Bool) { set("vid", on ? "auto" : "no") }

    func volume(_ done: @escaping (Double) -> Void) {
        queue.async {
            var value = 100.0
            if let mpv = self.mpv { mpv_get_property(mpv, "volume", MPV_FORMAT_DOUBLE, &value) }
            DispatchQueue.main.async { done(value) }
        }
    }

    // MARK: mpv

    private func run(_ arguments: [String]) {
        guard let mpv else { return }
        var pointers: [UnsafePointer<CChar>?] = arguments.map { UnsafePointer(strdup($0)) }
        pointers.append(nil)
        defer { pointers.forEach { free(UnsafeMutablePointer(mutating: $0)) } }
        check(mpv_command(mpv, &pointers), arguments[0])
    }

    private func readEvents() {
        while let mpv, let event = mpv_wait_event(mpv, 0)?.pointee, event.event_id != MPV_EVENT_NONE {
            switch event.event_id {
            case MPV_EVENT_PROPERTY_CHANGE:
                guard let property = event.data?.assumingMemoryBound(to: mpv_event_property.self).pointee else { continue }
                let value = property.format == MPV_FORMAT_NODE
                    ? property.data.flatMap { Self.value(of: $0.assumingMemoryBound(to: mpv_node.self).pointee) } : nil
                changed(String(cString: property.name), value, own: event.reply_userdata == 1)
            case MPV_EVENT_FILE_LOADED:
                fileLoaded = true
            case MPV_EVENT_PLAYBACK_RESTART:
                if waitingForPicture, fileLoaded {
                    waitingForPicture = false
                    Log.write("Playback started")
                    signal("mpv-event-video-ready", ["loadId": loadId, "ready": true])
                }
            case MPV_EVENT_END_FILE:
                guard let end = event.data?.assumingMemoryBound(to: mpv_event_end_file.self).pointee else { continue }
                ended(end)
            case MPV_EVENT_LOG_MESSAGE:
                guard let message = event.data?.assumingMemoryBound(to: mpv_event_log_message.self).pointee else { continue }
                print("[mpv] \(String(cString: message.prefix)): \(String(cString: message.text))", terminator: "")
            default: break
            }
        }
    }

    private func ended(_ end: mpv_event_end_file) {
        switch end.reason {
        case MPV_END_FILE_REASON_EOF:
            hasMedia = false
            signal("mpv-event-ended", ["reason": "eof"])
        case MPV_END_FILE_REASON_ERROR:
            hasMedia = false
            let message = String(cString: mpv_error_string(end.error))
            Log.write("Playback failed: \(message)")
            signal("mpv-event-ended", ["reason": "error", "error": ["code": 85, "message": "Native player: \(message)", "critical": true] as [String: Any]])
        default: break
        }
        reportPlaying()
    }

    private func changed(_ name: String, _ value: Any?, own: Bool) {
        if own {
            paused = value as? Bool ?? true
            return reportPlaying()
        }
        if Self.frequent.contains(name) {
            pending[name] = .some(value)
            guard !flushScheduled else { return }
            flushScheduled = true
            queue.asyncAfter(deadline: .now() + 0.25) {
                self.flushScheduled = false
                let changes = self.pending
                self.pending = [:]
                for (name, value) in changes { self.report(name, value) }
            }
            return
        }
        report(name, value)
    }

    private func report(_ name: String, _ value: Any?) {
        var data = value
        if value == nil, name == "seeking" || name == "paused-for-cache" || name == "eof-reached" { data = false }
        if value == nil, name == "track-list" { data = [Any]() }
        if name == "mpv-version", let text = value as? String { data = text.replacingOccurrences(of: "mpv v", with: "").replacingOccurrences(of: "mpv ", with: "") }
        signal("mpv-prop-change", ["name": name, "data": data ?? NSNull()])
    }

    private func reportPlaying() {
        let playing = hasMedia && !paused
        DispatchQueue.main.async { self.onPlayingChanged(playing) }
    }

    @discardableResult
    private func check(_ status: Int32, _ what: String) -> Bool {
        if status < 0 { Log.write("mpv \(what): \(String(cString: mpv_error_string(status)))") }
        return status >= 0
    }

    // MARK: Values

    /// How mpv spells a value of the page. JSON's true and false are numbers to Swift, hence the type check.
    static func text(_ value: Any) -> String? {
        switch value {
        case let text as String: return text
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return number.boolValue ? "yes" : "no" }
            return number.stringValue
        default: return nil
        }
    }

    /// An mpv value as JSON. Numbers JSON can't hold become nil.
    static func value(of node: mpv_node) -> Any? {
        switch node.format {
        case MPV_FORMAT_STRING: return node.u.string.map { String(cString: $0) }
        case MPV_FORMAT_FLAG: return node.u.flag != 0
        case MPV_FORMAT_INT64: return NSNumber(value: node.u.int64)
        case MPV_FORMAT_DOUBLE: return node.u.double_.isFinite ? NSNumber(value: node.u.double_) : nil
        case MPV_FORMAT_NODE_ARRAY:
            guard let list = node.u.list?.pointee else { return [Any]() }
            return (0..<Int(list.num)).map { value(of: list.values[$0]) ?? NSNull() }
        case MPV_FORMAT_NODE_MAP:
            var map: [String: Any] = [:]
            guard let list = node.u.list?.pointee else { return map }
            for i in 0..<Int(list.num) {
                if let key = list.keys[i], let entry = value(of: list.values[i]) { map[String(cString: key)] = entry }
            }
            return map
        default: return nil
        }
    }
}
