@main
enum CheckStrips {
    static func main() {
        for best in [true, false] {
            for height in Array(1...4097) + [8192, 16384, 20001, 65535, 100000] {
                let plan = StripPlan(height: height, best: best)
                var bottom = 0
                for i in 0..<plan.count {
                    let rows = plan.visible(i)
                    let crop = plan.input(i)
                    precondition(rows.lowerBound == bottom && !rows.isEmpty)
                    precondition(crop.lowerBound <= bottom && crop.upperBound >= rows.upperBound)
                    precondition(crop.upperBound <= height && crop.count <= 768)
                    precondition(plan.index(at: rows.lowerBound) == i)
                    precondition(plan.index(at: rows.upperBound - 1) == i)
                    precondition(crop.lowerBound % (256 - plan.overlap) == 0)
                    bottom = rows.upperBound
                }
                precondition(bottom == height && plan.index(at: height) == plan.count - 1)
            }
        }
        print("Strip geometry passed for both quality settings")
    }
}
