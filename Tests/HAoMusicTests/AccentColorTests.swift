import SwiftUI
import XCTest
@testable import HAoMusic

/// Accent color (chen 2026-12-02: 设置 → 外观 → 强调色): hex parsing,
/// light/dark variants, and the default-red fallback. Pure logic only —
/// no singletons, no UserDefaults.
final class AccentColorTests: XCTestCase {
    // MARK: - Hex parsing

    func testHexParsesWithAndWithoutHash() {
        XCTAssertEqual(Color(hex: "#EC4949")?.toHexString(), "#EC4949")
        XCTAssertEqual(Color(hex: "EC4949")?.toHexString(), "#EC4949")
        XCTAssertEqual(Color(hex: "ec4949")?.toHexString(), "#EC4949")
    }

    func testHexRejectsInvalid() {
        XCTAssertNil(Color(hex: ""))
        XCTAssertNil(Color(hex: "EC49"))
        XCTAssertNil(Color(hex: "EC49490"))
        XCTAssertNil(Color(hex: "ZZZZZZ"))
        XCTAssertNil(Color(hex: "#ZZZZZZ"))
    }

    func testHexRoundTrip() {
        for hex in ["000000", "FFFFFF", "1A2B3C", "F97316", "22C55E", "0EA5E9", "EC4899"] {
            XCTAssertEqual(Color(hex: hex)?.toHexString(), "#\(hex)")
        }
    }

    // MARK: - Light / dark variants

    func testDarkerReducesComponents() {
        XCTAssertEqual(Color(hex: "808080")?.darker(by: 0.5).toHexString(), "#404040")
        XCTAssertEqual(Color(hex: "808080")?.darker(by: 0).toHexString(), "#808080")
        XCTAssertEqual(Color(hex: "808080")?.darker(by: 1).toHexString(), "#000000")
    }

    func testLighterRaisesComponents() {
        XCTAssertEqual(Color(hex: "000000")?.lighter(by: 0.5).toHexString(), "#808080")
        XCTAssertEqual(Color(hex: "808080")?.lighter(by: 0).toHexString(), "#808080")
        XCTAssertEqual(Color(hex: "808080")?.lighter(by: 1).toHexString(), "#FFFFFF")
    }

    // MARK: - Resolver

    func testResolveAccentDefaultsToRed() {
        XCTAssertEqual(Theme.resolveAccent(customHex: nil).toHexString(), "#EC4949")
    }

    func testResolveAccentUsesCustomHex() {
        XCTAssertEqual(Theme.resolveAccent(customHex: "0EA5E9").toHexString(), "#0EA5E9")
    }

    func testResolveAccentFallsBackOnInvalidHex() {
        XCTAssertEqual(Theme.resolveAccent(customHex: "not-a-color").toHexString(), "#EC4949")
    }

    // MARK: - Presets

    func testPresetsAreValidHex() {
        for preset in Theme.accentPresets {
            XCTAssertNotNil(Color(hex: preset.hex), preset.name)
            XCTAssertFalse(preset.name.isEmpty)
        }
    }

    func testDefaultPresetMatchesDefaultAccent() {
        XCTAssertEqual(Theme.accentPresets.first?.hex, Theme.defaultAccentHex)
        XCTAssertEqual(Color(hex: Theme.defaultAccentHex)?.toHexString(),
                       Theme.defaultAccent.toHexString())
    }
}
