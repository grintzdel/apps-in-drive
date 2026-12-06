import SwiftUI

public struct StatusBadge: View {
  let word: String
  let symbol: String
  let tone: Tone
  let detail: String?
  let showsSymbol: Bool
  @Environment(\.colorSchemeContrast) private var contrast

  public init(_ status: AppStatus, detail: String? = nil, showsSymbol: Bool = true) {
    self.init(word: status.word, symbol: status.symbol, tone: status.tone, detail: detail, showsSymbol: showsSymbol)
  }

  public init(word: String, symbol: String, tone: Tone, detail: String? = nil, showsSymbol: Bool = true) {
    self.word = word
    self.symbol = symbol
    self.tone = tone
    self.detail = detail
    self.showsSymbol = showsSymbol
  }

  public var body: some View {
    HStack(spacing: Spacing.xs) {
      if showsSymbol { Image(systemName: symbol).accessibilityHidden(true) }
      Text(word)
    }
    .font(.captionStrong)
    .foregroundStyle(tone.foreground.color)
    .padding(.horizontal, Spacing.s)
    .padding(.vertical, Spacing.xxs)
    .background(tone.ground.color, in: Capsule())
    .overlay { if contrast == .increased { Capsule().strokeBorder(tone.foreground.color, lineWidth: 1) } }
    .fixedSize()
    .help(detail ?? "")
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(word)
    .accessibilityValue(detail ?? "")
  }
}
