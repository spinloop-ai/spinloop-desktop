import Foundation
import Testing
@testable import SpinloopDesktopCore

@Suite
struct StopPolicyTests {
    @Test func testMissingBlankAndAmbiguousTargetsAreRejected() throws {
        #expect(throws: StopPolicyError.missingTarget, performing: { try StopPolicy.request() })
        #expect(throws: StopPolicyError.blankInstanceID, performing: { try StopPolicy.request(instanceId: "  \t") })
        #expect(throws: StopPolicyError.ambiguousTarget, performing: { try StopPolicy.request(instanceId: "one", all: true, confirmed: true) })
    }

    @Test func testStopAllRequiresConfirmationAndEncodesOnlyAllTrue() throws {
        #expect(throws: StopPolicyError.confirmationRequired, performing: { try StopPolicy.request(all: true) })
        #expect(throws: StopPolicyError.confirmationRequired, performing: { try StopRequest(all: true) })
        let request = try StopPolicy.request(all: true, confirmed: true)
        let data = try JSONEncoder().encode(request)
        #expect(String(data: data, encoding: .utf8) == #"{"all":true}"#)
    }

    @Test func testInstanceStopEncodesNonEmptyID() throws {
        let request = try StopPolicy.request(instanceId: "  instance-1  ")
        let data = try JSONEncoder().encode(request)
        #expect(String(data: data, encoding: .utf8) == #"{"instanceId":"instance-1"}"#)
    }
}
