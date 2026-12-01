import Foundation

var speechHelperLabel: String {
    #if DEBUG
    if ProcessInfo.processInfo.environment["SOTTO_TESTING"] == "1",
       let label = ProcessInfo.processInfo.environment["SOTTO_HELPER_TEST_LABEL"] {
        return label
    }
    #endif
    return "com.divingsbysangam.sotto.whisper-service"
}

@objc protocol SpeechHelperProtocol {
    func handshake(_ build: String, reply: @escaping (Data) -> Void)
    func warmUp(_ requestID: String, reply: @escaping (Data) -> Void)
    func status(reply: @escaping (Data) -> Void)
    func transcribe(_ audio: FileHandle, fileExtension: String, translate: Bool, options: Data, requestID: String, reply: @escaping (Data) -> Void)
    func preview(_ samples: Data, options: Data, requestID: String, reply: @escaping (Data) -> Void)
    func cancel(_ requestID: String, reply: @escaping () -> Void)
    func retryLoad(_ requestID: String, reply: @escaping (Data) -> Void)
    func shutdown(reply: @escaping () -> Void)
}

struct SpeechHelperStatus: Codable, Equatable {
    let build: String
    let phase: String
    let progress: Double
    let verified: Bool
    let canRetry: Bool
    let message: String?
}

struct SpeechHelperResponse: Codable, Equatable {
    enum Code: String, Codable { case unavailable, modelUnavailable, cancelled, invalidRequest, staleBuild, failure }
    var status: SpeechHelperStatus?
    var text: String?
    var language: String?
    var code: Code?
    var message: String?
}
