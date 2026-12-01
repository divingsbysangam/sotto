import Darwin
import Foundation

var executablePath = [CChar](repeating: 0, count: 4096)
guard proc_pidpath(getpid(), &executablePath, UInt32(executablePath.count)) > 0 else { exit(1) }
let executableURL = URL(fileURLWithPath: String(cString: executablePath)).resolvingSymlinksInPath()
let contentsURL = executableURL.deletingLastPathComponent().deletingLastPathComponent()
guard let info = NSDictionary(contentsOf: contentsURL.appendingPathComponent("Info.plist")),
      let appIdentifier = info["CFBundleIdentifier"] as? String,
      let appBuild = info["CFBundleVersion"] as? String,
      let appRequirement = CodeSigningRequirement.peer(identifier: appIdentifier) else { exit(1) }
let manifestURL = contentsURL.appendingPathComponent("Resources/model-manifest.json")
let tokenizerManifestURL = contentsURL.appendingPathComponent("Resources/tokenizer-manifest.json")
guard FileManager.default.isReadableFile(atPath: manifestURL.path),
      FileManager.default.isReadableFile(atPath: tokenizerManifestURL.path) else { exit(1) }

let host = MainActor.assumeIsolated {
    SpeechHelperHost(build: SpeechBuildStamp.value(version: appBuild, stamp: info["SottoBuildStamp"] as? String), manifestURL: manifestURL, tokenizerManifestURL: tokenizerManifestURL)
}
let delegate = SpeechHelperListener(host: host, requirement: appRequirement)
let listener = NSXPCListener(machServiceName: speechHelperLabel)
listener.delegate = delegate
listener.resume()
dispatchMain()
