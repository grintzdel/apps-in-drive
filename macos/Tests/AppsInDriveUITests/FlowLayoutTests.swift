import CoreGraphics
import Testing
@testable import AppsInDriveUI

@Suite struct FlowLayoutTests {
  @Test func everythingStaysOnOneLineWhenItFits() {
    #expect(FlowLayout.lines(widths: [40, 60, 30], maxWidth: 200, spacing: 8) == [0..<3])
  }

  @Test func theNextItemGoesToANewLineWhenItAndItsSpacingDoNotFit() {
    #expect(FlowLayout.lines(widths: [40, 60, 30], maxWidth: 108, spacing: 8) == [0..<2, 2..<3])
    #expect(FlowLayout.lines(widths: [40, 60, 30], maxWidth: 107, spacing: 8) == [0..<1, 1..<3])
  }

  @Test func anItemWiderThanTheLineSitsAloneOnItsLine() {
    #expect(FlowLayout.lines(widths: [20, 300, 20], maxWidth: 100, spacing: 8) == [0..<1, 1..<2, 2..<3])
  }

  @Test func withoutAWidthEverythingIsOneLine() {
    #expect(FlowLayout.lines(widths: [400, 600], maxWidth: nil, spacing: 8) == [0..<2])
  }

  @Test func nothingToPlaceMakesNoLine() {
    #expect(FlowLayout.lines(widths: [], maxWidth: 100, spacing: 8).isEmpty)
  }
}
