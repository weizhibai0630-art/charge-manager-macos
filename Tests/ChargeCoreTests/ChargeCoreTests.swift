import Foundation
import XCTest
import ChargeCore

final class ChargeCoreTests: XCTestCase {
    func testPresetValidationAllowsThreeIndependentIntegerValues() throws {
        XCTAssertEqual(try ChargePolicy.parsePresets([" 40 ", "40", "100"]), [40, 40, 100])
        XCTAssertThrowsError(try ChargePolicy.parsePresets(["50", "80"])) { error in
            XCTAssertEqual(error as? PresetValidationError, .invalidCount)
        }
        for value in ["39", "101", "80.5", "80%"] {
            XCTAssertThrowsError(try ChargePolicy.parsePresets(["50", value, "100"])) { error in
                XCTAssertEqual(error as? PresetValidationError, .invalidValue(slot: 2))
            }
        }
    }

    func testModelPreservesOriginalPresetsWithoutRoundingToNativeLimits() throws {
        let settings = ChargeSettings(targetLimit: 79, presets: [50, 79, 100], appearance: .dark)
        let decoded = try JSONDecoder().decode(ChargeSettings.self, from: JSONEncoder().encode(settings))

        XCTAssertEqual(decoded, settings)
        XCTAssertEqual(ChargeSettings().presets, [50, 80, 100])
        XCTAssertTrue(ChargePolicy.limits.contains(79))
        XCTAssertFalse(ChargePolicy.supportsNativeLimit(79))
        XCTAssertEqual((40...100).filter(ChargePolicy.supportsNativeLimit), [80, 85, 90, 95, 100])
    }

    func testReadingSettingsRecoversInvalidFieldsIndependently() throws {
        let data = Data(#"{"targetLimit":101,"presets":[40,60,100],"appearance":"invalid"}"#.utf8)
        let settings = try JSONDecoder().decode(ChargeSettings.self, from: data)

        XCTAssertEqual(settings, ChargeSettings(targetLimit: 80, presets: [40, 60, 100], appearance: .system))
    }

    func testBackendRetainsOnePercentStepsWithoutChangingSystemPresets() {
        XCTAssertEqual(ChargeBackend.extended.limitRange, 40...100)
        XCTAssertEqual(ChargeBackend.extended.limitStep, 1)
        XCTAssertEqual(ChargeBackend.system.limitRange, 80...100)
        XCTAssertEqual(ChargeBackend.system.limitStep, 5)
        XCTAssertTrue(ChargeBackend.extended.supports(79))
        XCTAssertFalse(ChargeBackend.system.supports(79))
        XCTAssertFalse(ChargeBackend.system.supports(81))
        XCTAssertTrue(ChargeBackend.system.supports(85))
        XCTAssertTrue(ChargeBackend.system.supports(100))
    }
}
