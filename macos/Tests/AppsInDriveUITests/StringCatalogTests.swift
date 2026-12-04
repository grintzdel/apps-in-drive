import Foundation
import Testing

private struct Catalog: Decodable {
  struct Unit: Decodable {
    let state: String?
    let value: String
  }

  struct Localization: Decodable {
    let stringUnit: Unit?
    let variations: [String: [String: Variation]]?
  }

  struct Variation: Decodable {
    let stringUnit: Unit
  }

  struct Entry: Decodable {
    let localizations: [String: Localization]?
  }

  let sourceLanguage: String
  let strings: [String: Entry]

  static func load() throws -> Catalog {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Sources/AppsInDrive/Resources/Localizable.xcstrings")
    return try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
  }
}

private func french(_ entry: Catalog.Entry) -> [Catalog.Unit] {
  guard let french = entry.localizations?["fr"] else { return [] }
  if let unit = french.stringUnit { return [unit] }
  return french.variations?.values.flatMap { $0.values.map(\.stringUnit) } ?? []
}

private func placeholders(_ text: String) -> [String] {
  text.matches(of: #/%(?:\d+\$)?(lld|ld|d|@|f|%)/#).map { String($0.output.1) }.filter { $0 != "%" }.sorted()
}

@Suite struct StringCatalogTests {
  @Test func englishIsTheSourceLanguage() throws {
    #expect(try Catalog.load().sourceLanguage == "en")
  }

  @Test func everyStringHasItsFrench() throws {
    let missing = try Catalog.load().strings.filter { french($0.value).isEmpty }.keys.sorted()
    #expect(missing.isEmpty, "No French for \(missing)")
  }

  @Test func everyFrenchStringIsMarkedTranslated() throws {
    let unfinished = try Catalog.load().strings.filter { french($0.value).contains { $0.state != "translated" } }
    #expect(unfinished.isEmpty, "French not marked translated for \(unfinished.keys.sorted())")
  }

  @Test func theFrenchKeepsThePlaceholdersOfTheEnglish() throws {
    let catalog = try Catalog.load()
    let wrong = catalog.strings.filter { key, entry in
      french(entry).contains { placeholders($0.value) != placeholders(key) }
    }
    #expect(wrong.isEmpty, "Placeholders differ for \(wrong.keys.sorted())")
  }
}
