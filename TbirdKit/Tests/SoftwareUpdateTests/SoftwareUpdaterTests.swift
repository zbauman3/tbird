import Foundation
import Sparkle
import Testing
@testable import SoftwareUpdate

@MainActor
@Suite struct SoftwareUpdaterTests {
    @Test func buildsWithoutAFeedNeverLook() {
        // The build setting for the address is empty in builds for development.
        for info in [[:], ["SUFeedURL": ""], ["SUFeedURL": "http://example.com/appcast.xml"]] as [[String: Any]] {
            #expect(!SoftwareUpdater.hasFeed(info))
        }
        #expect(SoftwareUpdater.hasFeed(["SUFeedURL": "https://example.com/appcast.xml"]))
        #expect(SoftwareUpdater(bundle: .main) == nil)
    }

    @Test func onlyRealProblemsAreReported() {
        func error(_ code: SUError) -> NSError { NSError(domain: SUSparkleErrorDomain, code: Int(code.rawValue)) }
        #expect(!SoftwareUpdater.isProblem(error(.noUpdateError)))
        #expect(!SoftwareUpdater.isProblem(error(.installationCanceledError)))
        #expect(SoftwareUpdater.isProblem(error(.downloadError)))
        #expect(SoftwareUpdater.isProblem(error(.signatureError)))
        // Codes only mean something together with their domain.
        #expect(SoftwareUpdater.isProblem(NSError(domain: NSCocoaErrorDomain, code: Int(SUError.noUpdateError.rawValue))))
    }
}
