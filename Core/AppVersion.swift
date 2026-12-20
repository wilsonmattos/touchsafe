import Foundation

// What the app says about itself: the version and, in parentheses, the build number, such as "1.5.0 (2026121902)".
// The version is set by hand in the project; iOS/archive.sh and Mac/archive.sh write the build number in, see number.sh.
// The only place that reads CFBundleVersion (check.sh version).
enum AppVersion {
    #if DEBUG
    nonisolated(unsafe) static var demo: [String:Any]?      // for the Mac's pictures, which are drawn without an app around them
    #endif
    static var shown: String {
        #if DEBUG
        if let demo { return shown(demo) }
        #endif
        return shown(Bundle.main.infoDictionary ?? [:])
    }
    static func shown(_ info: [String:Any]) -> String {
        let version = info["CFBundleShortVersionString"] as? String ?? "", build = info["CFBundleVersion"] as? String ?? ""
        return build.isEmpty || build == version ? version : "\(version) (\(build))"
    }
}
