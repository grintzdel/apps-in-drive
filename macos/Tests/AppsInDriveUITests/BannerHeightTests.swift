import AppKit
import SwiftUI
import Testing
@testable import AppsInDriveUI

@MainActor @Suite struct BannerHeightTests {
  private let message = String(repeating: "Apps in Drive needs to finish moving its files from an older version. ", count: 2)

  private func smallestHeight(growsToFit: Bool) -> CGFloat {
    NSHostingController(
      rootView: Banner(.attention, message: message) { EmptyView() }.environment(\.bannerGrowsToFit, growsToFit)
    )
    .sizeThatFits(in: CGSize(width: 40, height: 0)).height
  }

  @Test func aBannerAboveTheListDoesNotDemandTheHeightOfItsNarrowestLayout() {
    #expect(smallestHeight(growsToFit: false) < 200)
  }

  @Test func aBannerInARowStillGrowsToShowItsWholeText() {
    #expect(smallestHeight(growsToFit: true) > 200)
  }
}
