import AppKit

public enum MenuBarGlyph {
  public enum State: Sendable { case idle, inUse }

  private static let blocks: [(CGFloat, CGFloat)] = [(4.2, 8.8), (7.8, 8.8), (11.4, 8.8), (6, 12), (9.6, 12), (7.8, 15.2)]

  public static func image(_ state: State) -> NSImage {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
      NSColor.black.setFill()
      NSColor.black.setStroke()
      switch state {
      case .idle:
        let tile = NSBezierPath(roundedRect: NSRect(x: 3.7, y: 1.7, width: 10.6, height: 4.8), xRadius: 1.7, yRadius: 1.7)
        tile.lineWidth = 1.4
        tile.stroke()
      case .inUse:
        let tile = NSBezierPath(roundedRect: NSRect(x: 3, y: 1, width: 12, height: 6.2), xRadius: 2.4, yRadius: 2.4)
        tile.move(to: NSPoint(x: 8, y: 2.3))
        tile.line(to: NSPoint(x: 8, y: 5.9))
        tile.line(to: NSPoint(x: 11, y: 4.1))
        tile.close()
        tile.windingRule = .evenOdd
        tile.fill()
      }
      for (x, y) in blocks {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: 2.4, height: 2.4), xRadius: 0.5, yRadius: 0.5).fill()
      }
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "Apps in Drive"
    return image
  }
}
