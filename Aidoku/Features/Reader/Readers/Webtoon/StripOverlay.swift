import UIKit

// Run one bounded crop at a time across all visible cells. No full-height
// enlarged texture is allocated or inserted in the image pipeline cache.
private actor StripRenderer {
    static let shared = StripRenderer()

    func render(_ source: CGImage, plan: StripPlan, index: Int) async -> CGImage? {
        guard !Task.isCancelled,
              let model = try? await ModelManager.shared.getEnabledModel() as? MultiArrayModel,
              !Task.isCancelled else { return nil }
        return autoreleasepool { () -> CGImage? in
            let rows = plan.input(index)
            let visible = plan.visible(index)
            let rect = CGRect(x: 0, y: rows.lowerBound, width: source.width, height: rows.count)
            guard let input = source.cropping(to: rect),
                  let output = model.processStrip(input, overlap: plan.overlap) else { return nil }
            let top = 2 * (visible.lowerBound - rows.lowerBound)
            return output.cropping(to: CGRect(x: 0, y: top, width: output.width, height: 2 * visible.count))
        }
    }
}

@MainActor
final class StripOverlay {
    private let source: CGImage
    private let plan: StripPlan
    private weak var host: UIView?
    private var layers: [Int: CALayer] = [:]
    private var wanted: [Int] = []
    private var rendering: Int?
    private var task: Task<Void, Never>?
    private var failed = false

    init(source: CGImage, host: UIView) {
        self.source = source
        self.host = host
        plan = StripPlan(height: source.height, best: AppSettings.reader.upscaleQuality.get() == .best)
    }

    func matches(_ image: CGImage, host: UIView) -> Bool {
        source === image && self.host === host
    }

    func reset() {
        task?.cancel()
        task = nil
        rendering = nil
        wanted = []
        layers.values.forEach { $0.removeFromSuperlayer() }
        layers.removeAll()
    }

    func update(in viewport: UIView) {
        guard !failed, let host, host.window != nil, host.bounds.height > 0 else { return }
        let visible = host.convert(viewport.bounds, from: viewport).intersection(host.bounds)
        guard !visible.isEmpty else {
            reset()
            return
        }
        let factor = CGFloat(source.height) / host.bounds.height
        let first = plan.index(at: Int(visible.minY * factor))
        let last = plan.index(at: Int(visible.maxY * factor))
        // Render visible sections first, then one neighbor in each direction.
        var indices = Array(first...last)
        if last + 1 < plan.count { indices.append(last + 1) }
        if first > 0 { indices.append(first - 1) }
        wanted = indices
        if let rendering, !wanted.contains(rendering) {
            task?.cancel()
            task = nil
            self.rendering = nil
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, layer) in layers {
            if wanted.contains(index) {
                layer.frame = frame(for: index, in: host)
            } else {
                layer.removeFromSuperlayer()
                layers[index] = nil
            }
        }
        CATransaction.commit()
        startNext()
    }

    private func frame(for index: Int, in view: UIView) -> CGRect {
        let rows = plan.visible(index)
        let unit = view.bounds.height / CGFloat(source.height)
        let y = CGFloat(rows.lowerBound) * unit
        let end = CGFloat(rows.upperBound) * unit
        return CGRect(x: 0, y: y, width: view.bounds.width, height: end - y)
    }

    private func startNext() {
        guard task == nil, let index = wanted.first(where: { layers[$0] == nil }) else { return }
        rendering = index
        task = Task { [weak self, source, plan] in
            let finish = ActivityLog.begin("Upscale · section \(index + 1) of \(plan.count)")
            let result = await StripRenderer.shared.render(source, plan: plan, index: index)
            finish(result == nil ? "no result" : Task.isCancelled ? "done, no longer needed" : "done")
            guard !Task.isCancelled, let self, let host = self.host else { return }
            self.task = nil
            self.rendering = nil
            guard let result else {
                self.failed = true
                self.reset()
                LogManager.logger.error("Real-CUGAN failed to render a strip. Showing original.")
                return
            }
            let layer = CALayer()
            layer.contents = result
            layer.frame = self.frame(for: index, in: host)
            host.layer.insertSublayer(layer, at: 0)
            self.layers[index] = layer
            self.startNext()
        }
    }
}
