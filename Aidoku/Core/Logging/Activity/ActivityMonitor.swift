//
//  ActivityMonitor.swift
//  Aidoku
//

import UIKit

@_silgen_name("aidoku_build_uuid")
private func buildUUID(_ out: UnsafeMutablePointer<UInt8>) -> Int32

/// Feeds the activity log: screens, frame timing, redraw counts, memory and device state.
@MainActor
final class ActivityMonitor: NSObject {
    static let shared = ActivityMonitor()

    private(set) var screen = "Launch"

    private var link: CADisplayLink?
    private var watchdog: StallWatchdog?
    private var observing = false

    private var lastFrame: CFTimeInterval = 0
    private var windowStart: CFTimeInterval = 0
    private var frames = 0
    private var late = 0
    private var worst: CFTimeInterval = 0
    private var redraws: [String: Int] = [:]
    private var tracedWrites = 0

    /// Start or stop to match the setting.
    func apply() {
        if UserDefaults.standard.bool(forKey: ActivityLog.settingKey) {
            start()
        } else {
            link?.invalidate()
            link = nil
            watchdog?.pause()
            ActivityLog.shared.stop()
        }
    }

    /// Counts how often a view is rebuilt. Reported once a second, never one line each.
    static func redraw(_ name: String) {
        guard shared.link != nil else { return }
        shared.redraws[name, default: 0] += 1
    }

    func screenChanged(_ controller: UIViewController, appeared: Bool) {
        guard ActivityLog.shared.isOn, let name = Self.name(of: controller) else { return }
        if appeared { screen = name }
        ActivityLog.shared.write("Screen \(appeared ? "opened" : "closed") · \(name)")
    }

    private func start() {
        guard link == nil else { return }
        ActivityLog.shared.start(header: header())
        UIViewController.installActivityHooks()
        observe()

        let watchdog = watchdog ?? StallWatchdog()
        self.watchdog = watchdog
        watchdog.start()

        resetWindow()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard UIApplication.shared.applicationState == .active else {
            watchdog?.pause()
            resetWindow()
            return
        }
        watchdog?.pulse()
        let now = CACurrentMediaTime()
        if lastFrame > 0 {
            let gap = now - lastFrame
            frames += 1
            if gap > max(link.duration * 1.75, 0.025) { late += 1 }
            worst = max(worst, gap)
        } else {
            windowStart = now
        }
        lastFrame = now
        if now - windowStart >= 1 {
            summarize(now - windowStart)
            resetWindow()
            lastFrame = now
            windowStart = now
        }
    }

    private func summarize(_ duration: CFTimeInterval) {
        guard late > 1 || worst > 0.05 || !redraws.isEmpty else { return }
        var line = "Frames · \(Int((Double(frames) / duration).rounded())) per second · \(late) late · worst \(Int(worst * 1000)) ms"
        if !redraws.isEmpty {
            let counts = redraws.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
            line += " · redrawn: \(counts)"
        }
        line += " · \(Self.memory()) MB · \(screen)"
        ActivityLog.shared.write(line)
    }

    private func resetWindow() {
        lastFrame = 0
        windowStart = 0
        frames = 0
        late = 0
        worst = 0
        redraws = [:]
    }

    private func observe() {
        guard !observing else { return }
        observing = true
        let center = NotificationCenter.default
        let events: [(Notification.Name, String)] = [
            (UIApplication.didBecomeActiveNotification, "App active"),
            (UIApplication.willResignActiveNotification, "App inactive"),
            (UIApplication.didEnterBackgroundNotification, "App in background"),
            (UIApplication.didReceiveMemoryWarningNotification, "MEMORY WARNING"),
            (UIApplication.userDidTakeScreenshotNotification, "Screenshot taken")
        ]
        for (name, text) in events {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if name == UIApplication.willResignActiveNotification { self?.watchdog?.pause() }
                    ActivityLog.note("\(text) · \(Self.memory()) MB")
                    ActivityLog.shared.flush()
                }
            }
        }
        // Saved settings can redraw views. Count them, and show what saved the first few.
        center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil) { [weak self] _ in
            guard ActivityLog.shared.isOn else { return }
            let stack = Thread.callStackReturnAddresses.map(\.uintValue)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    Self.redraw("(settings saved)")
                    guard self.tracedWrites < 12 else { return }
                    self.tracedWrites += 1
                    ActivityLog.shared.write("Setting saved by \(StallWatchdog.describe(stack))")
                }
            }
        }
        for name in [ProcessInfo.thermalStateDidChangeNotification, Notification.Name.NSProcessInfoPowerStateDidChange] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { ActivityLog.note(Self.condition()) }
            }
        }
    }

    private func header() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        let found = buildUUID(&bytes) == 1
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: &system.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        let settings = UserDefaults.standard
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        return [
            "Log started \(day.string(from: Date()))",
            "build \(found ? bytes.map { String(format: "%02X", $0) }.joined() : "unknown")",
            "\(model) iOS \(UIDevice.current.systemVersion)",
            "screen up to \(UIScreen.main.maximumFramesPerSecond) Hz",
            Self.condition(),
            "upscale \(settings.bool(forKey: "Reader.upscaleImages") ? "on" : "off")",
            "long strips \(settings.bool(forKey: "Reader.cuganStrips") ? "on" : "off")"
        ].joined(separator: " · ")
    }

    private static func condition() -> String {
        let heat = switch ProcessInfo.processInfo.thermalState {
            case .nominal: "normal"
            case .fair: "warm"
            case .serious: "hot"
            case .critical: "very hot"
            @unknown default: "unknown"
        }
        return "temperature \(heat) · Low Power \(ProcessInfo.processInfo.isLowPowerModeEnabled ? "on" : "off")"
    }

    private static func memory() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : 0
    }

    // Type names only. A controller's title can be a gallery title, so it's never read.
    private static func name(of controller: UIViewController) -> String? {
        let kind = type(of: controller)
        let full = String(reflecting: kind)
        if full.contains("PresentationHostingController") { return "SwiftUI sheet" }
        if full.contains("<") {
            // A SwiftUI screen: use the first Aidoku view named inside the host.
            guard let range = full.range(of: #"(?<=[<, (])Aidoku\.[A-Z]\w*"#, options: .regularExpression) else { return nil }
            return String(full[range].dropFirst("Aidoku.".count))
        }
        let own = Bundle(for: kind) == .main
        guard own || controller is UIAlertController || controller is UIActivityViewController else { return nil }
        return String(describing: kind)
    }
}

/// Notes where touches start and end. Typed text and on-screen words are never read.
final class ActivityWindow: UIWindow {
    private struct Start {
        let point: CGPoint
        let time: TimeInterval
        let target: String
        let waited: Int
    }

    private var touches: [ObjectIdentifier: Start] = [:]

    override func sendEvent(_ event: UIEvent) {
        if event.type == .touches, ActivityLog.shared.isOn {
            for touch in event.allTouches ?? [] where touch.window === self { follow(touch) }
        }
        super.sendEvent(event)
    }

    private func follow(_ touch: UITouch) {
        let id = ObjectIdentifier(touch)
        switch touch.phase {
            case .began:
                touches[id] = Start(
                    point: touch.location(in: self),
                    time: touch.timestamp,
                    target: Self.describe(touch.view),
                    waited: Int((ProcessInfo.processInfo.systemUptime - touch.timestamp) * 1000)
                )
            case .ended, .cancelled:
                guard let start = touches.removeValue(forKey: id) else { return }
                let end = touch.location(in: self)
                let x = end.x - start.point.x
                let y = end.y - start.point.y
                let distance = (x * x + y * y).squareRoot()
                let time = touch.timestamp - start.time
                let action = if distance >= 12 {
                    "Swipe \(abs(x) > abs(y) ? (x > 0 ? "right" : "left") : (y > 0 ? "down" : "up")) \(Int(distance)) pt in \(Int(time * 1000)) ms"
                } else if time >= 0.45 {
                    "Long press \(Int(time * 1000)) ms"
                } else {
                    "Tap"
                }
                ActivityLog.note(
                    "\(action) at \(Int(start.point.x)),\(Int(start.point.y)) · \(start.target) · \(ActivityMonitor.shared.screen)"
                        + (touch.phase == .cancelled ? " · cancelled" : "")
                        + (start.waited > 50 ? " · app reacted after \(start.waited) ms" : "")
                )
            default:
                break
        }
    }

    private static func describe(_ view: UIView?) -> String {
        guard let view else { return "nothing" }
        var next: UIView? = view
        while let item = next {
            if item is UITextField || item is UITextView { return "text field" }
            if item is UITabBar { return "tab bar" }
            if item is UINavigationBar { return "navigation bar" }
            if item is UIToolbar { return "toolbar" }
            next = item.superview
        }
        return String(String(describing: type(of: view)).prefix(60))
    }
}

extension UIViewController {
    private static var hooksInstalled = false

    static func installActivityHooks() {
        guard !hooksInstalled else { return }
        hooksInstalled = true
        for (original, replacement) in [
            (#selector(UIViewController.viewDidAppear(_:)), #selector(UIViewController.activityDidAppear(_:))),
            (#selector(UIViewController.viewDidDisappear(_:)), #selector(UIViewController.activityDidDisappear(_:)))
        ] {
            guard
                let first = class_getInstanceMethod(UIViewController.self, original),
                let second = class_getInstanceMethod(UIViewController.self, replacement)
            else { continue }
            method_exchangeImplementations(first, second)
        }
    }

    // The implementations are exchanged, so these call the original methods.
    @objc private func activityDidAppear(_ animated: Bool) {
        activityDidAppear(animated)
        ActivityMonitor.shared.screenChanged(self, appeared: true)
    }

    @objc private func activityDidDisappear(_ animated: Bool) {
        activityDidDisappear(animated)
        ActivityMonitor.shared.screenChanged(self, appeared: false)
    }
}
