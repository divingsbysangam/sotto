import Foundation

enum SpeechBuildStamp {
    static func value(version: String, stamp: String?) -> String {
        guard let stamp, !stamp.isEmpty else { return version }
        return "\(version):\(stamp)"
    }

    static var current: String {
        value(version: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
              stamp: Bundle.main.object(forInfoDictionaryKey: "SottoBuildStamp") as? String)
    }
}
