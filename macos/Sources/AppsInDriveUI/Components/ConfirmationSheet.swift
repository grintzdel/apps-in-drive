import AppKit
import SwiftUI

public struct ConfirmationSheet<Content: View, Footer: View>: View {
  let icon: NSImage?
  let title: String
  let subtitle: String
  let content: Content
  let footer: Footer
  @AccessibilityFocusState private var titleFocused: Bool

  public init(
    icon: NSImage?, title: String, subtitle: String, @ViewBuilder content: () -> Content,
    @ViewBuilder footer: () -> Footer
  ) {
    self.icon = icon
    self.title = title
    self.subtitle = subtitle
    self.content = content()
    self.footer = footer()
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: Spacing.l) {
      HStack(spacing: Spacing.m) {
        Group {
          if let icon {
            Image(nsImage: icon).resizable()
          } else {
            Image(systemName: "app.dashed").resizable().foregroundStyle(Palette.inkMuted)
          }
        }
        .frame(width: Size.iconAppSheet, height: Size.iconAppSheet)
        .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: Spacing.xs) {
          Text(title).font(.sheetTitle).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
            .accessibilityFocused($titleFocused)
          Text(subtitle).font(.body).foregroundStyle(Palette.inkMuted).monospacedDigit()
        }
      }
      content
      HStack(spacing: Spacing.s) { footer }
    }
    .padding(Spacing.xl)
    .frame(width: Size.sheetWidth)
    .onAppear { Task { titleFocused = true } }
  }
}
