import SwiftUI

public struct SummaryStat: View {
  let title: String
  let value: String
  let detail: String?

  public init(title: String, value: String, detail: String? = nil) {
    self.title = title
    self.value = value
    self.detail = detail
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      Text(title).font(.caption).foregroundStyle(Palette.inkMuted)
      Text(value).font(.headline)
      if let detail {
        // A wrapped detail with a fixed height grows as NavigationSplitView probes narrow widths and blanks the window.
        Text(detail).font(.callout).foregroundStyle(Palette.inkMuted).lineLimit(1).truncationMode(.middle).help(detail)
          .frame(maxWidth: Size.summaryDetailMax, alignment: .leading)
      }
    }
  }
}
