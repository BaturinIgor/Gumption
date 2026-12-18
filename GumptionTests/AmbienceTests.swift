import XCTest
@testable import Gumption

final class AmbienceTests: XCTestCase {
    func testRecordedSoundsAreBundled() {
        for ambience in Ambience.allCases {
            guard let name = ambience.fileName else { continue }
            XCTAssertNotNil(Bundle.main.url(forResource: name, withExtension: "m4a"), "\(name) missing from the app")
        }
    }

    func testOffByDefaultAndUnknownValuesFallBack() {
        let defaults = UserDefaults(suiteName: "ambience-tests")!
        defaults.removePersistentDomain(forName: "ambience-tests")
        XCTAssertEqual(Ambience.stored(defaults), .off)
        defaults.set("thunder", forKey: Ambience.key)
        XCTAssertEqual(Ambience.stored(defaults), .off)
        defaults.set("rain", forKey: Ambience.key)
        XCTAssertEqual(Ambience.stored(defaults), .rain)
    }

    func testEverySoundHasABackgroundPicture() {
        for ambience in Ambience.allCases where ambience != .off {
            XCTAssertNotNil(ambience.backgroundImage, "ambience-\(ambience.rawValue) missing from Assets")
        }
        XCTAssertNil(Ambience.off.backgroundImage)
    }
}
