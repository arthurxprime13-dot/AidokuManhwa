// Source-pixel coordinates. Adjacent bands reuse the same final model tile
// so the two halves of a join get identical context in Best Quality.
struct StripPlan {
    let height: Int
    let overlap: Int
    private let step: Int

    init(height: Int, best: Bool) {
        self.height = height
        overlap = best ? 40 : 0
        step = 3 * (256 - overlap)
    }

    var count: Int {
        max(1, (height - overlap / 2 + step - 1) / step)
    }

    func visible(_ i: Int) -> Range<Int> {
        let lower = i == 0 ? 0 : i * step + overlap / 2
        return lower..<min(height, (i + 1) * step + overlap / 2)
    }

    func input(_ i: Int) -> Range<Int> {
        (i * step)..<min(height, (i + 1) * step + overlap)
    }

    func index(at row: Int) -> Int {
        min(count - 1, max(0, row - overlap / 2) / step)
    }
}
