import Foundation

/// Safe resource lookup that works both inside a packaged macOS `.app` (`Bundle.main`)
/// and during `swift run` (`Bundle.module`).
enum AppResources {
    static func url(forResource name: String, withExtension ext: String, subdirectory: String? = nil) -> URL? {
        if let u = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: subdirectory) {
            return u
        }
        return Bundle.module.url(forResource: name, withExtension: ext, subdirectory: subdirectory)
    }
}
