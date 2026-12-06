import SwiftUI

public struct FlowLayout: Layout {
  let spacing: CGFloat
  let lineSpacing: CGFloat

  public init(spacing: CGFloat = Spacing.s, lineSpacing: CGFloat = Spacing.xs) {
    self.spacing = spacing
    self.lineSpacing = lineSpacing
  }

  static func lines(widths: [CGFloat], maxWidth: CGFloat?, spacing: CGFloat) -> [Range<Int>] {
    var lines: [Range<Int>] = []
    var start = 0
    var used: CGFloat = 0
    for (index, width) in widths.enumerated() {
      if index > start, let maxWidth, used + spacing + width > maxWidth {
        lines.append(start..<index)
        start = index
        used = width
      } else {
        used += (index > start ? spacing : 0) + width
      }
    }
    if start < widths.count { lines.append(start..<widths.count) }
    return lines
  }

  private func arrange(_ proposal: ProposedViewSize, _ subviews: Subviews) -> (sizes: [CGSize], lines: [Range<Int>]) {
    let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
    return (sizes, Self.lines(widths: sizes.map(\.width), maxWidth: proposal.width, spacing: spacing))
  }

  public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let (sizes, lines) = arrange(proposal, subviews)
    let widths = lines.map { line in line.map { sizes[$0].width }.reduce(0, +) + spacing * CGFloat(line.count - 1) }
    let heights = lines.map { line in line.map { sizes[$0].height }.max() ?? 0 }
    return CGSize(
      width: widths.max() ?? 0,
      height: heights.reduce(0, +) + lineSpacing * CGFloat(max(lines.count - 1, 0)))
  }

  public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let (sizes, lines) = arrange(ProposedViewSize(width: bounds.width, height: nil), subviews)
    var y = bounds.minY
    for line in lines {
      let height = line.map { sizes[$0].height }.max() ?? 0
      var x = bounds.minX
      for index in line {
        subviews[index].place(
          at: CGPoint(x: x, y: y + (height - sizes[index].height) / 2), anchor: .topLeading,
          proposal: ProposedViewSize(sizes[index]))
        x += sizes[index].width + spacing
      }
      y += height + lineSpacing
    }
  }
}
