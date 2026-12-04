import AppKit
import Testing
@testable import AppsInDriveUI

@Suite struct MenuBarGlyphTests {
  func inkedPixels(_ image: NSImage) -> Int {
    guard let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: 36, pixelsHigh: 36, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    else { return 0 }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: 36, height: 36))
    NSGraphicsContext.restoreGraphicsState()
    var count = 0
    for x in 0..<36 { for y in 0..<36 where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 { count += 1 } }
    return count
  }

  @Test func isATemplateOnTheEighteenPointGrid() {
    let image = MenuBarGlyph.image(.idle)
    #expect(image.isTemplate)
    #expect(image.size == NSSize(width: 18, height: 18))
  }

  @Test func fillsTheTileWhileAnAppIsInUse() {
    let idle = inkedPixels(MenuBarGlyph.image(.idle))
    #expect(idle > 0)
    #expect(inkedPixels(MenuBarGlyph.image(.inUse)) > idle)
  }
}
