import XCTest
@testable import HAoMusic
#if os(iOS)
import UIKit

/// App icon presets (A1–A6): option definitions, Info.plist registration,
/// and picker preview assets must all agree, or the switch fails at
/// runtime with no compile-time error to catch it.
final class AppIconTests: XCTestCase {
    // MARK: - Option definitions

    func testSixOptionsWithUniqueIdsAndNames() {
        XCTAssertEqual(AppIconOption.allCases.count, 6)
        let ids = AppIconOption.allCases.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        for option in AppIconOption.allCases {
            XCTAssertFalse(option.displayName.isEmpty)
        }
    }

    func testPrimaryOptionHasNilAlternateName() {
        XCTAssertNil(AppIconOption.a1.alternateIconName)
    }

    func testAlternateNamesAreDistinctAndMatchPlistKeys() {
        let names = AppIconOption.allCases.compactMap(\.alternateIconName)
        XCTAssertEqual(names.count, 5)
        XCTAssertEqual(Set(names).count, names.count)
        XCTAssertEqual(Set(names), ["AppIcon-Sunset", "AppIcon-Jade", "AppIcon-Starry", "AppIcon-Amber", "AppIcon-Orbit"])
    }

    func testPreviewImageNamesAreDistinct() {
        let names = AppIconOption.allCases.map(\.previewImageName)
        XCTAssertEqual(Set(names).count, names.count)
        XCTAssertEqual(Set(names), Set((1...6).map { "AppIconPreview-A\($0)" }))
    }

    // MARK: - Current-icon mapping

    func testOptionForNilIsPrimary() {
        XCTAssertEqual(AppIconOption.option(forAlternateIconName: nil), .a1)
    }

    func testOptionForKnownAlternateName() {
        XCTAssertEqual(AppIconOption.option(forAlternateIconName: "AppIcon-Jade"), .a3)
        XCTAssertEqual(AppIconOption.option(forAlternateIconName: "AppIcon-Orbit"), .a6)
    }

    func testOptionForUnknownNameFallsBackToPrimary() {
        XCTAssertEqual(AppIconOption.option(forAlternateIconName: "AppIcon-B1"), .a1)
        XCTAssertEqual(AppIconOption.option(forAlternateIconName: ""), .a1)
    }

    // MARK: - Info.plist registration (the test host is the app)

    func testAlternateIconsRegisteredInPlist() throws {
        let icons = try XCTUnwrap(Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any])
        let alternates = try XCTUnwrap(icons["CFBundleAlternateIcons"] as? [String: Any])
        XCTAssertEqual(Set(alternates.keys), ["AppIcon-Sunset", "AppIcon-Jade", "AppIcon-Starry", "AppIcon-Amber", "AppIcon-Orbit"])
        for (key, value) in alternates {
            let entry = try XCTUnwrap(value as? [String: Any], "alternate \(key) is not a dict")
            let files = try XCTUnwrap(entry["CFBundleIconFiles"] as? [String], "alternate \(key) has no icon files")
            XCTAssertTrue(files.contains(key), "alternate \(key) does not list its own icon set")
        }
    }

    // MARK: - Build settings (the build 12 bug)

    /// actool only compiles an alternate .appiconset into Assets.car when
    /// its name is listed in ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES.
    /// Build 12 registered A2–A6 in Info.plist but missed this setting, so
    /// the icons never made it into the bundle and iOS showed the grid
    /// placeholder after switching. Read the project file, not the plist:
    /// the plist was fine and its test passed while the bug shipped.
    func testAlternateIconsListedInBuildSettings() throws {
        let testFile = URL(fileURLWithPath: #file)
        let pbxproj = testFile
            .deletingLastPathComponent() // HAoMusicTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
            .appendingPathComponent("HAoMusic.xcodeproj/project.pbxproj")
        let text = try String(contentsOf: pbxproj, encoding: .utf8)
        let marker = "ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES"
        XCTAssertEqual(text.components(separatedBy: marker).count - 1, 2, "setting must be in both Debug and Release configs")
        let range = try XCTUnwrap(text.range(of: marker))
        let line = text[range.lowerBound...].prefix(while: { $0 != "\n" })
        for name in ["AppIcon-Sunset", "AppIcon-Jade", "AppIcon-Starry", "AppIcon-Amber", "AppIcon-Orbit"] {
            XCTAssertTrue(line.contains(name), "build setting is missing alternate icon \(name)")
        }
    }

    // MARK: - Preview assets in the bundle

    func testPreviewImagesExistInBundle() {
        for option in AppIconOption.allCases {
            XCTAssertNotNil(UIImage(named: option.previewImageName), "missing preview \(option.previewImageName)")
        }
    }

    // MARK: - Asset-catalog folders (the build 13 bug)

    /// The folder names in Assets.xcassets must match the plist keys and
    /// the build setting exactly. Build 13 had every name in the plist,
    /// the build setting AND the compiled car, yet A2/A3/A6 still showed
    /// the grid placeholder on device while A4/A5 rendered — the only
    /// difference left was history: those three names had already been
    /// switched to on build 12, whose car contained no alternate icons
    /// at all, so the system had cached the placeholder per name. Build
    /// 14 renames all five alternates, so no stale per-name cache can
    /// shadow the new sets; this test pins the rename so a future edit
    /// cannot silently reintroduce a mismatched folder name.
    func testAlternateAppIconSetsExistInAssetCatalog() throws {
        let testFile = URL(fileURLWithPath: #file)
        let xcassets = testFile
            .deletingLastPathComponent() // HAoMusicTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
            .appendingPathComponent("Sources/HAoMusic/Resources/Assets.xcassets")
        let fm = FileManager.default
        let entries = try fm.contentsOfDirectory(atPath: xcassets.path)
        let sets = Set(entries.filter { $0.hasPrefix("AppIcon-") && $0.hasSuffix(".appiconset") }
            .map { String($0.dropLast(".appiconset".count)) })
        XCTAssertEqual(sets, ["AppIcon-Sunset", "AppIcon-Jade", "AppIcon-Starry", "AppIcon-Amber", "AppIcon-Orbit"])
        for name in ["AppIcon-Sunset", "AppIcon-Jade", "AppIcon-Starry", "AppIcon-Amber", "AppIcon-Orbit"] {
            let dir = xcassets.appendingPathComponent("\(name).appiconset")
            for file in ["icon-60@2x.png", "icon-60@3x.png", "icon-76@2x.png", "icon-83.5@2x.png", "icon-1024.png", "Contents.json"] {
                XCTAssertTrue(fm.fileExists(atPath: dir.appendingPathComponent(file).path), "\(name) is missing \(file)")
            }
        }
    }
}
#endif
