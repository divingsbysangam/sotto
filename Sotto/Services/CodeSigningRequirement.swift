import Foundation
import Security
import CryptoKit

enum CodeSigningRequirement {
    static func make(identifier: String, team: String?, leafSHA1: String?) -> String? {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-_"))
        guard !identifier.isEmpty, identifier.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        guard let hash = leafSHA1, hash.count == 40,
              hash.unicodeScalars.allSatisfy({ CharacterSet(charactersIn: "0123456789ABCDEF").contains($0) }) else { return nil }
        return "certificate leaf = H\"\(hash)\" and identifier \"\(identifier)\""
    }

    static func peer(identifier: String) -> String? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let values = info as? [String: Any] else { return nil }
        let team = values[kSecCodeInfoTeamIdentifier as String] as? String
        let certs = values[kSecCodeInfoCertificates as String] as? [SecCertificate]
        let hash = certs?.first.map { cert in
            Insecure.SHA1.hash(data: SecCertificateCopyData(cert) as Data).map { String(format: "%02X", $0) }.joined()
        }
        return make(identifier: identifier, team: team, leafSHA1: hash)
    }
}
