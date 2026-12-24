//
//  ActivityLog.swift
//  Aidoku
//

import Foundation

/// A timeline of taps, screens, loading steps and stalls, kept in a file so it survives a crash.
/// Callers must never pass titles, addresses, account values or typed text.
final class ActivityLog: @unchecked Sendable {
    static let shared = ActivityLog()
    static let settingKey = "Logs.activity"

    private static let maxSize = 3_000_000

    private let queue = DispatchQueue(label: "app.aidoku.activity-log", qos: .utility)
    private let lock = NSLock()
    private var active = false

    // only used on the queue
    private var handle: FileHandle?
    private var buffer = Data()
    private var size = 0
    private var flushScheduled = false
    private let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    private let directory = FileManager.default.applicationSupportDirectory
        .appendingPathComponent("ActivityLog", isDirectory: true)
    private var current: URL { directory.appendingPathComponent("current.txt") }
    private var previous: URL { directory.appendingPathComponent("previous.txt") }

    var isOn: Bool {
        lock.lock()
        defer { lock.unlock() }
        return active
    }

    static func note(_ text: @autoclosure () -> String) {
        guard shared.isOn else { return }
        shared.write(text())
    }

    /// Notes how long a step took. Returns the closure to call when it ends.
    static func begin(_ step: String) -> (_ result: String) -> Void {
        guard shared.isOn else { return { _ in } }
        let start = ProcessInfo.processInfo.systemUptime
        shared.write("\(step) · started")
        return { result in
            let ms = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
            note("\(step) · \(result) · \(ms) ms")
        }
    }

    func start(header: String) {
        lock.lock()
        let wasActive = active
        active = true
        lock.unlock()
        guard !wasActive else { return }
        queue.async { [self] in
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            rotate()
        }
        write(header)
    }

    func stop() {
        guard isOn else { return }
        write("Log turned off")
        lock.lock()
        active = false
        lock.unlock()
        queue.async { [self] in
            flushNow()
            try? handle?.close()
            handle = nil
        }
    }

    func write(_ text: String) {
        let date = Date()
        queue.async { [self] in
            guard handle != nil else { return }
            let line = Data("\(formatter.string(from: date)) \(text)\n".utf8)
            buffer.append(line)
            size += line.count
            if size > Self.maxSize {
                flushNow()
                rotate()
            } else if buffer.count > 16_000 {
                flushNow()
            } else if !flushScheduled {
                flushScheduled = true
                queue.asyncAfter(deadline: .now() + 1) { [self] in
                    flushScheduled = false
                    flushNow()
                }
            }
        }
    }

    func flush() {
        queue.async { [self] in flushNow() }
    }

    func clear() {
        queue.async { [self] in
            buffer = Data()
            let wasOpen = handle != nil
            try? handle?.close()
            handle = nil
            try? FileManager.default.removeItem(at: current)
            try? FileManager.default.removeItem(at: previous)
            if wasOpen { rotate() }
        }
    }

    /// Joins the earlier and current parts in a temporary file for sharing.
    func export() async -> URL? {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                flushNow()
                let name = DateFormatter()
                name.locale = Locale(identifier: "en_US_POSIX")
                name.dateFormat = "yyyy-MM-dd_HH-mm-ss"
                let target = FileManager.default.temporaryDirectory
                    .appendingPathComponent("Aidoku-activity_\(name.string(from: Date())).txt")
                var data = Data()
                for (title, url) in [("EARLIER", previous), ("CURRENT", current)] {
                    guard let part = try? Data(contentsOf: url), !part.isEmpty else { continue }
                    data.append(Data("===== \(title) =====\n".utf8))
                    data.append(part)
                }
                do {
                    guard !data.isEmpty else { throw CocoaError(.fileNoSuchFile) }
                    try data.write(to: target, options: .atomic)
                    continuation.resume(returning: target)
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func flushNow() {
        guard let handle, !buffer.isEmpty else { return }
        try? handle.write(contentsOf: buffer)
        buffer = Data()
    }

    // The last session stays available, so a log survives a crash and a relaunch.
    private func rotate() {
        try? handle?.close()
        handle = nil
        let files = FileManager.default
        if files.fileExists(atPath: current.path) {
            try? files.removeItem(at: previous)
            try? files.moveItem(at: current, to: previous)
        }
        files.createFile(atPath: current.path, contents: nil)
        handle = try? FileHandle(forWritingTo: current)
        size = 0
    }
}
