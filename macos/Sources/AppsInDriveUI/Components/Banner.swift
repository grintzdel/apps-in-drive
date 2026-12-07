import SwiftUI

public enum BannerKind: Sendable {
  case done, checked, attention, failed, inUse, locked

  public var symbol: String {
    switch self {
    case .done: "checkmark.circle"
    case .checked: "checkmark.seal.fill"
    case .attention: "exclamationmark.triangle.fill"
    case .failed: "xmark.octagon.fill"
    case .inUse: "circle.inset.filled"
    case .locked: "lock.fill"
    }
  }

  public var tone: Tone {
    switch self {
    case .done, .inUse, .locked: .neutral
    case .checked: .verified
    case .attention: .warning
    case .failed: .error
    }
  }
}

extension EnvironmentValues {
  // Above a List, a fixed height lets NavigationSplitView's narrow width probes push the whole column out of the window.
  @Entry public var bannerGrowsToFit = true
}

public struct Banner<Actions: View>: View {
  @Environment(\.bannerGrowsToFit) private var growsToFit
  let kind: BannerKind
  let message: String
  let details: String?
  let onClose: (() -> Void)?
  let actions: Actions
  @State private var showsDetails = false

  public init(
    _ kind: BannerKind, message: String, details: String? = nil, onClose: (() -> Void)? = nil,
    @ViewBuilder actions: () -> Actions
  ) {
    self.kind = kind
    self.message = message
    self.details = details
    self.onClose = onClose
    self.actions = actions()
  }

  public var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
      Image(systemName: kind.symbol)
        .foregroundStyle(kind.tone.foreground.color)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Spacing.s) {
        Text(message).font(.body).foregroundStyle(Palette.ink)
          .fixedSize(horizontal: false, vertical: growsToFit)
          .frame(maxWidth: .infinity, alignment: .leading)
          .layoutPriority(1)
        HStack(spacing: Spacing.s) {
          actions
          if details != nil {
            Button(showsDetails ? String(localized: "Hide details") : String(localized: "Details")) { showsDetails.toggle() }
          }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        if showsDetails, let details {
          Text(details)
            .font(.detailMono)
            .foregroundStyle(Palette.ink)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.s)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.m))
        }
      }
      Spacer(minLength: 0)
      if let onClose {
        Button(action: onClose) { Image(systemName: "xmark") }
          .buttonStyle(.borderless)
          .accessibilityLabel("Close")
      }
    }
    .padding(.vertical, Spacing.m)
    .padding(.horizontal, Spacing.l)
    .background(kind.tone.ground.color, in: RoundedRectangle(cornerRadius: Radius.l))
    .onAppear { AccessibilityNotification.Announcement(message).post() }
  }
}

extension Banner where Actions == EmptyView {
  public init(_ kind: BannerKind, message: String, details: String? = nil, onClose: (() -> Void)? = nil) {
    self.init(kind, message: message, details: details, onClose: onClose) { EmptyView() }
  }
}
