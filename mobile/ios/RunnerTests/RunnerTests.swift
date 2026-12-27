import Flutter
import UIKit
import XCTest

class RunnerTests: XCTestCase {

  @MainActor
  func testLaunchCreatesFlutterWindow() async {
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
    XCTAssertTrue(windows.contains { $0.rootViewController is FlutterViewController })
  }

}
