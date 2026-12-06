import AppKit
import SwiftUI

public struct RowInk: ShapeStyle {
  let token: PaletteToken

  public init(_ token: PaletteToken) {
    self.token = token
  }

  public func resolve(in environment: EnvironmentValues) -> Color {
    environment.backgroundProminence == .increased ? Self.onFill(token) : token.color
  }

  public static func onFill(_ token: PaletteToken) -> Color {
    Color(nsColor: .alternateSelectedControlTextColor).opacity(onFillOpacity(token))
  }

  public static func onFillOpacity(_ token: PaletteToken) -> Double {
    token == .inkMuted ? 0.9 : 1
  }
}
