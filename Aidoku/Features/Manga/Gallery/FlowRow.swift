import SwiftUI

/// Items side by side, continuing on the next line when the width runs out.
struct FlowRow<Content: View>: View {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(iOS 16.0, *) {
            FlowLayout(spacing: spacing, lineSpacing: lineSpacing) { content() }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: spacing, content: content)
            }
        }
    }
}

@available(iOS 16.0, *)
private struct FlowLayout: Layout {
    let spacing: CGFloat
    let lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrange(subviews, width: bounds.width).frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var line = 0 // index of the first item on the current line
        var x: CGFloat = 0
        var y: CGFloat = 0
        var height: CGFloat = 0
        var widest: CGFloat = 0

        func center() {
            for index in line..<frames.count {
                frames[index].origin.y = y + (height - frames[index].height) / 2
            }
        }
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if size.width > width {
                size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
                size.width = min(size.width, width)
            }
            if x > 0, x + size.width > width + 0.5 {
                center()
                y += height + lineSpacing
                x = 0
                height = 0
                line = frames.count
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            height = max(height, size.height)
            widest = max(widest, x - spacing)
        }
        center()
        return (frames, CGSize(width: widest, height: y + height))
    }
}
