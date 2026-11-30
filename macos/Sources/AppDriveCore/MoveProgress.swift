import Foundation

public struct MoveProgress: Equatable, Sendable {
  public enum Step: String, CaseIterable, Sendable {
    case copy, check, upload, verify

    public var number: Int { Step.allCases.firstIndex(of: self)! + 1 }

    public var title: String {
      switch self {
      case .copy: "Copie de l'app dans une image"
      case .check: "Vérification de la copie"
      case .upload: "Envoi vers le drive"
      case .verify: "Contrôle de l'image sur le drive"
      }
    }
  }

  public private(set) var step: Step = .copy
  public private(set) var fraction: Double?

  public init() {}

  public mutating func read(_ line: String) {
    if line.hasPrefix("@"), let next = Step(rawValue: String(line.dropFirst())) {
      step = next
      fraction = nil
    } else if step == .upload, let value = RcloneProgress.fraction(in: line) {
      fraction = value
    }
  }

  public mutating func copied(bytes: Int64, of total: Int64) {
    guard step == .copy, total > 0 else { return }
    fraction = min(Double(bytes) / Double(total), 0.99)
  }
}
