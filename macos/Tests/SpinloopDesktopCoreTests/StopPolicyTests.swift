import Foundation
import XCTest
@testable import SpinloopDesktopCore

final class StopPolicyTests: XCTestCase {
    func testMissingBlankAndAmbiguousTargetsAreRejected() throws {
        XCTAssertThrowsError(try StopPolicy.request()) { XCTAssertEqual($0 as? StopPolicyError, .missingTarget) }
        XCTAssertThrowsError(try StopPolicy.request(instanceId: "  \t")) { XCTAssertEqual($0 as? StopPolicyError, .blankInstanceID) }
        XCTAssertThrowsError(try StopPolicy.request(instanceId: "one", all: true, confirmed: true)) { XCTAssertEqual($0 as? StopPolicyError, .ambiguousTarget) }
    }

    func testStopAllRequiresConfirmationAndEncodesOnlyAllTrue() throws {
        XCTAssertThrowsError(try StopPolicy.request(all: true)) { XCTAssertEqual($0 as? StopPolicyError, .confirmationRequired) }
        XCTAssertThrowsError(try StopRequest(all: true)) { XCTAssertEqual($0 as? StopPolicyError, .confirmationRequired) }
        let request = try StopPolicy.request(all: true, confirmed: true)
        let data = try JSONEncoder().encode(request)
        XCTAssertEqual(String(data: data, encoding: .utf8), #"{"all":true}"#)
    }

    func testInstanceStopEncodesNonEmptyID() throws {
        let request = try StopPolicy.request(instanceId: "  instance-1  ")
        let data = try JSONEncoder().encode(request)
        XCTAssertEqual(String(data: data, encoding: .utf8), #"{"instanceId":"instance-1"}"#)
    }
}
