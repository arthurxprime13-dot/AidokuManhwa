// Source-pixel coordinates. Adjacent bands reuse the same final model tile
// so the two halves of a join get identical context in Best Quality.
struct StripPlan {
    let height: Int
    let overlap: Int
    private let step: Int
    private let cut: Int

    init(height: Int, best: Bool) {
        self.height = height
        overlap = best ? 40 : 0
        step = 3 * (256 - overlap)
        // Cut inside a shared 256px tile, away from both 40px blending ramps.
        cut = best ? 128 : 0
    }

    var count: Int {
        max(1, (height - cut + step - 1) / step)
    }

    func visible(_ i: Int) -> Range<Int> {
        let lower = i == 0 ? 0 : i * step + cut
        return lower..<min(height, (i + 1) * step + cut)
    }

    func input(_ i: Int) -> Range<Int> {
        (i * step)..<min(height, (i + 1) * step + cut * 2)
    }

    func index(at row: Int) -> Int {
        min(count - 1, max(0, row - cut) / step)
    }
}
