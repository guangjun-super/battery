import Foundation

enum AppResourceLocatorError: LocalizedError {
    case missing(String)

    var errorDescription: String? {
        switch self {
        case let .missing(path):
            return "Missing bundled resource: \(path)"
        }
    }
}

struct AppResourceLocator {
    private let bundle: Bundle

    init(bundle: Bundle = .module) {
        self.bundle = bundle
    }

    func setupScriptURL() throws -> URL {
        try resourceURL(relativePath: "setup.sh")
    }

    func bundledBatteryScriptURL() throws -> URL {
        try resourceURL(relativePath: "battery.sh")
    }

    func assetURL(named assetName: String) throws -> URL {
        try resourceURL(relativePath: "assets/\(assetName).png")
    }

    private func resourceURL(relativePath: String) throws -> URL {
        guard let resourceRoot = bundle.resourceURL else {
            throw AppResourceLocatorError.missing(relativePath)
        }

        let resourceURL = resourceRoot.appendingPathComponent(relativePath)
        guard FileManager.default.fileExists(atPath: resourceURL.path) else {
            throw AppResourceLocatorError.missing(relativePath)
        }

        return resourceURL
    }
}
