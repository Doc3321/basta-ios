import SwiftUI

/// A row whose pieces wrap to the next line, as `flex-wrap` on the site; follows the reading
/// direction by itself.
struct WrapRow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = rows(width: proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? lines.map(\.width).max() ?? 0,
                      height: lines.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, lines.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in rows(width: bounds.width, subviews) {
            var x = bounds.minX
            for i in line.items {
                let size = subviews[i].sizeThatFits(.init(width: bounds.width, height: nil))
                let width = min(size.width, bounds.width)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: .init(width: width, height: size.height))
                x += width + spacing
            }
            y += line.height + spacing
        }
    }

    private struct Line {
        var items: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(width: CGFloat, _ subviews: Subviews) -> [Line] {
        var lines: [Line] = []
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.init(width: width, height: nil))
            let w = min(size.width, width)
            if var last = lines.last, last.width + spacing + w <= width {
                last.items.append(i)
                last.width += spacing + w
                last.height = max(last.height, size.height)
                lines[lines.count - 1] = last
            } else {
                lines.append(Line(items: [i], width: w, height: size.height))
            }
        }
        return lines
    }
}
