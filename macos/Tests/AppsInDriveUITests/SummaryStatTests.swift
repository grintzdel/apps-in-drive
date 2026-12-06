import AppKit
import SwiftUI
import Testing
@testable import AppsInDriveUI

@MainActor @Suite struct SummaryStatTests {
  func height(detail: String, width: CGFloat) -> CGFloat {
    NSHostingController(rootView: SummaryStat(title: "Drive", value: "iCloud Drive", detail: detail))
      .sizeThatFits(in: CGSize(width: width, height: 10_000)).height
  }

  @Test func aLongDetailLeavesRoomForTheOtherStats() {
    let path = "/private/tmp/some-long-folder/home/Library/Mobile Documents/com~apple~CloudDocs/apps-in-drive"
    let width = NSHostingController(rootView: SummaryStat(title: "Drive", value: "iCloud Drive", detail: path))
      .sizeThatFits(in: CGSize(width: 2_000, height: 10_000)).width
    #expect(width <= Size.summaryDetailMax)
  }

  @Test func aDetailTooLongForItsColumnStaysOnOneLine() {
    let path = "/Users/someone/Library/Mobile Documents/com~apple~CloudDocs/apps-in-drive"
    for width: CGFloat in [40, 120, 300] {
      #expect(height(detail: path, width: width) == height(detail: "r2:apps", width: width))
    }
  }
}
