//
//  StallWatchdog.swift
//  Aidoku
//

import Foundation
import QuartzCore

@_silgen_name("aidoku_thread_stack")
private func threadStack(_ thread: UInt32, _ out: UnsafeMutablePointer<UInt>, _ max: Int32) -> Int32

/// Watches the main thread from a second thread. When the interface stops responding,
/// it records which code the main thread was running.
final class StallWatchdog: @unchecked Sendable {
    private static let threshold = 0.08
    private static let depth = 60
    private static let maxSamples = 5

    private let lock = NSLock()
    private var beat: CFTimeInterval = 0 // zero while paused
    private var running = false
    private let mainThread: UInt32

    /// Create on the main thread.
    init() {
        mainThread = pthread_mach_thread_np(pthread_self())
    }

    func pulse() {
        lock.lock()
        beat = CACurrentMediaTime()
        lock.unlock()
    }

    func pause() {
        lock.lock()
        beat = 0
        lock.unlock()
    }

    func start() {
        lock.lock()
        defer { lock.unlock() }
        guard !running else { return }
        running = true
        let thread = Thread { [weak self] in self?.watch() }
        thread.name = "app.aidoku.stall-watchdog"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    private func watch() {
        let frames = UnsafeMutablePointer<UInt>.allocate(capacity: Self.depth)
        var stalledBeat: CFTimeInterval = 0
        var stacks: [[UInt]] = []
        while true {
            lock.lock()
            let last = beat
            lock.unlock()
            if stalledBeat != 0 && last != stalledBeat {
                report(stacks, duration: last == 0 ? nil : last - stalledBeat)
                stalledBeat = 0
                stacks = []
            }
            guard last > 0 else {
                usleep(400_000)
                continue
            }
            if CACurrentMediaTime() - last > Self.threshold {
                stalledBeat = last
                if stacks.count < Self.maxSamples {
                    let count = threadStack(mainThread, frames, Int32(Self.depth))
                    stacks.append(Array(UnsafeBufferPointer(start: frames, count: Int(count))))
                }
            }
            usleep(25_000)
        }
    }

    private func report(_ stacks: [[UInt]], duration: CFTimeInterval?) {
        guard ActivityLog.shared.isOn else { return }
        let length = duration.map { "\(Int($0 * 1000)) ms" } ?? "until the app left the screen"
        var lines = ["STALL \(length)"]
        var seen = Set<String>()
        for stack in stacks {
            let text = Self.describe(stack)
            if !text.isEmpty && seen.insert(text).inserted {
                lines.append("    running: \(text)")
            }
        }
        ActivityLog.shared.write(lines.joined(separator: "\n"))
        ActivityLog.shared.flush()
    }

    // The deepest calls first, then only Aidoku's own calls. Offsets are resolved with the build's dSYM.
    static func describe(_ stack: [UInt]) -> String {
        var parts: [String] = []
        for (index, address) in stack.enumerated() {
            var info = Dl_info()
            guard
                dladdr(UnsafeRawPointer(bitPattern: address), &info) != 0,
                let path = info.dli_fname,
                let base = info.dli_fbase
            else { continue }
            let image = String(cString: path).split(separator: "/").last.map(String.init) ?? "?"
            let offset = String(address - UInt(bitPattern: base), radix: 16)
            if image == "Aidoku" {
                parts.append("Aidoku+0x\(offset)")
            } else if index < 24 {
                // iOS hides most of its own names. Show each library once instead of repeating it.
                let symbol = info.dli_sname.map { String(cString: $0) } ?? "<redacted>"
                let part = symbol == "<redacted>" ? image : "\(image):\(symbol.prefix(120))"
                if parts.last != part { parts.append(part) }
            }
        }
        return parts.joined(separator: " < ")
    }
}
