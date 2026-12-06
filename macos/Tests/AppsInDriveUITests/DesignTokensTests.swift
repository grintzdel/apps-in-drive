import CoreGraphics
import SwiftUI
import Testing
@testable import AppsInDriveUI

@Suite struct PaletteTests {
  @Test func carriesTheDraftValuesInBothThemes() {
    #expect(PaletteToken.inkMuted.light == 0x5E5E5E)
    #expect(PaletteToken.inkMuted.dark == 0xA8A8A8)
    #expect(PaletteToken.drive.light == 0x6A4BD6)
    #expect(PaletteToken.verified.dark == 0x3FCBB8)
    #expect(PaletteToken.errorSoft.light == 0xF5E2DF)
    #expect(PaletteToken.progress.light == PaletteToken.link.light)
    #expect(PaletteToken.progressSoft.dark == PaletteToken.surfaceAlt.dark)
  }

  @Test(arguments: [false, true])
  func textReadsOnEveryGroundItIsMeantFor(dark: Bool) {
    let grounds: [PaletteToken] = [.surface, .surfaceAlt, .macSoft, .driveSoft, .verifiedSoft, .warningSoft, .errorSoft]
    for ink in [PaletteToken.ink, .inkMuted] {
      for ground in grounds {
        #expect(Contrast.ratio(ink.value(dark: dark), ground.value(dark: dark)) >= 4.5, "\(ink) on \(ground)")
      }
    }
  }

  @Test(arguments: [false, true])
  func stateColorsReadOnTheirOwnGroundAndOnSurfaces(dark: Bool) {
    let pairs: [(PaletteToken, PaletteToken)] = [
      (.mac, .macSoft), (.drive, .driveSoft), (.verified, .verifiedSoft), (.warning, .warningSoft), (.error, .errorSoft),
    ]
    for (state, soft) in pairs {
      for ground in [soft, .surface, .surfaceAlt] {
        #expect(Contrast.ratio(state.value(dark: dark), ground.value(dark: dark)) >= 4.5, "\(state) on \(ground)")
      }
    }
  }

  @Test func macReadsDarkerThanMutedText() {
    #expect(Contrast.ratio(PaletteToken.mac.light, PaletteToken.surface.light)
      > Contrast.ratio(PaletteToken.inkMuted.light, PaletteToken.surface.light))
  }

  @Test func measuresContrastLikeWCAG() {
    #expect(abs(Contrast.ratio(0x000000, 0xFFFFFF) - 21) < 0.01)
    #expect(abs(Contrast.ratio(0x777777, 0xFFFFFF) - 4.48) < 0.01)
  }
}

@Suite struct MetricsTests {
  @Test func spacingStepsAreMultiplesOfFourButTheBadgeOne() {
    #expect([Spacing.xxs, Spacing.xs, Spacing.s, Spacing.m, Spacing.l, Spacing.xl, Spacing.xxl] == [2, 4, 8, 12, 16, 20, 32])
  }

  @Test func radiiAndSizesFollowTheDraft() {
    #expect([Radius.s, Radius.m, Radius.l] == [4, 6, 10])
    #expect(Size.iconAppRow == 40)
    #expect(Size.iconAppDetail == 64)
    #expect(Size.iconAppMenu == 16)
    #expect(Size.iconAppSheet == 48)
    let rowAroundIcon: CGFloat = Spacing.m + Size.iconAppRow + Spacing.m
    #expect(Size.rowMinHeight == rowAroundIcon)
    #expect(Size.sheetWidth == 520)
  }
}

@Suite struct AppStatusTests {
  @Test(arguments: [
    (AppStatus.onMac, "On this Mac", "laptopcomputer", Tone.mac),
    (.keptOnMac, "Kept on this Mac", "pin.fill", .mac),
    (.onDrive, "On the drive", "externaldrive", .drive),
    (.checked, "Checked", "checkmark.seal.fill", .verified),
    (.notChecked, "Not checked", "exclamationmark.triangle.fill", .warning),
    (.checkFailed, "Check failed", "xmark.octagon.fill", .error),
    (.stopped, "Stopped", "xmark.octagon.fill", .error),
    (.inUse, "In use", "circle.inset.filled", .neutral),
  ])
  func namesEachStateWithAWordASymbolAndATone(status: AppStatus, word: String, symbol: String, tone: Tone) {
    #expect(status.word == word)
    #expect(status.symbol == symbol)
    #expect(status.tone == tone)
  }

  @Test func ordersBadgesByPlaceThenEventThenActivity() {
    #expect([AppStatus.inUse, .checked, .onDrive, .keptOnMac].sorted() == [.onDrive, .keptOnMac, .checked, .inUse])
  }

  @Test func eachToneHasAColorAndASoftGround() {
    #expect(Tone.verified.foreground == .verified)
    #expect(Tone.verified.ground == .verifiedSoft)
    #expect(Tone.neutral.foreground == .inkMuted)
    #expect(Tone.neutral.ground == .surfaceAlt)
  }
}

@Suite struct BannerKindTests {
  @Test(arguments: [
    (BannerKind.done, "checkmark.circle", PaletteToken.inkMuted, PaletteToken.surfaceAlt),
    (.checked, "checkmark.seal.fill", .verified, .verifiedSoft),
    (.attention, "exclamationmark.triangle.fill", .warning, .warningSoft),
    (.failed, "xmark.octagon.fill", .error, .errorSoft),
    (.inUse, "circle.inset.filled", .inkMuted, .surfaceAlt),
    (.locked, "lock.fill", .inkMuted, .surfaceAlt),
  ])
  func pairsASymbolAndAGroundWithEachKind(kind: BannerKind, symbol: String, color: PaletteToken, ground: PaletteToken) {
    #expect(kind.symbol == symbol)
    #expect(kind.tone.foreground == color)
    #expect(kind.tone.ground == ground)
  }
}

@Suite struct IncreaseContrastTests {
  @Test(arguments: [false, true])
  func textReachesSevenToOneOnEveryGround(dark: Bool) {
    let grounds: [PaletteToken] = [.surface, .surfaceAlt, .macSoft, .driveSoft, .verifiedSoft, .warningSoft, .errorSoft]
    for ink in [PaletteToken.ink, .inkMuted] {
      for ground in grounds {
        let ratio = Contrast.ratio(ink.value(dark: dark, highContrast: true), ground.value(dark: dark, highContrast: true))
        #expect(ratio >= 7, "\(ink) on \(ground)")
      }
    }
  }

  @Test(arguments: [false, true])
  func stateColorsReachSevenToOneOnTheirGrounds(dark: Bool) {
    let pairs: [(PaletteToken, PaletteToken)] = [
      (.mac, .macSoft), (.drive, .driveSoft), (.verified, .verifiedSoft), (.warning, .warningSoft), (.error, .errorSoft),
    ]
    for (state, soft) in pairs {
      for ground in [soft, .surface, .surfaceAlt] {
        let ratio = Contrast.ratio(state.value(dark: dark, highContrast: true), ground.value(dark: dark, highContrast: true))
        #expect(ratio >= 7, "\(state) on \(ground)")
      }
    }
  }

  @Test func leavesTheStandardColorsAlone() {
    for token in PaletteToken.allCases {
      #expect(token.value(dark: false, highContrast: false) == token.light)
      #expect(token.value(dark: true, highContrast: false) == token.dark)
    }
  }
}

@Suite struct RowInkTests {
  private func environment(_ prominence: BackgroundProminence) -> EnvironmentValues {
    var environment = EnvironmentValues()
    environment.backgroundProminence = prominence
    return environment
  }

  @Test func keepsThePaletteColorOnAPlainRow() {
    #expect(RowInk(.inkMuted).resolve(in: environment(.standard)) == PaletteToken.inkMuted.color)
    #expect(RowInk(.error).resolve(in: environment(.standard)) == PaletteToken.error.color)
  }

  @Test func turnsToTheOnFillColorOnASelectedRow() {
    #expect(RowInk(.inkMuted).resolve(in: environment(.increased)) == RowInk.onFill(.inkMuted))
    #expect(RowInk(.error).resolve(in: environment(.increased)) == RowInk.onFill(.error))
    #expect(RowInk.onFill(.inkMuted) != PaletteToken.inkMuted.color)
  }

  @Test(arguments: [0x0063E1 as UInt32, 0x0059D1])
  func textReadsOnTheAccentFill(fill: UInt32) {
    for token in [PaletteToken.ink, .inkMuted, .error, .verified, .warning] {
      let ink = Contrast.blend(0xFFFFFF, opacity: RowInk.onFillOpacity(token), over: fill)
      #expect(Contrast.ratio(ink, fill) >= 4.5, "\(token) on \(String(fill, radix: 16))")
    }
  }

  @Test func mutedTextStaysQuieterThanTextOnTheFill() {
    #expect(RowInk.onFillOpacity(.inkMuted) < RowInk.onFillOpacity(.ink))
  }
}
