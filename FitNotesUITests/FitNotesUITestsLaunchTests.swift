//
//  FitNotesUITestsLaunchTests.swift
//  FitNotesUITests
//
//  Created by Reed Rawlings on 10/14/25.
//

import XCTest

final class FitNotesUITestsLaunchTests: XCTestCase {

    override class var runsForEachTargetApplicationUIConfiguration: Bool {
        true
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testLaunch() throws {
        let app = XCUIApplication()
        // Keep the store local: UI-test builds are often unsigned, and CloudKit traps without
        // the iCloud entitlement.
        app.launchArguments.append("-disableCloudSync")
        app.launch()

        // Insert steps here to perform after app launch but before taking a screenshot,
        // such as logging into a test account or navigating somewhere in the app

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Launch Screen"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
