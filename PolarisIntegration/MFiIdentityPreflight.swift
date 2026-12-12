// Polaris private CI validation. Reuses the application's actual MFi identity
// initializer; never prints credential bytes or underlying Security errors.
import Foundation
import Darwin

@main
struct MFiIdentityPreflight {
    enum CheckFailure: Error {
        case invalidBinding(String)
    }

    static func requiredData(_ name: String) throws -> Data {
        guard let value = ProcessInfo.processInfo.environment[name],
              !value.isEmpty else {
            throw CheckFailure.invalidBinding(name)
        }
        let compact = value.components(separatedBy: .whitespacesAndNewlines).joined()
        guard let data = Data(base64Encoded: compact), !data.isEmpty else {
            throw CheckFailure.invalidBinding(name)
        }
        return data
    }

    static func main() {
        do {
            let chain = try requiredData("AXILANE_MFI_CERTIFICATE_P7B_B64")
            let leaf = try requiredData("AXILANE_MFI_LEAF_CER_B64")
            let key = try requiredData("AXILANE_MFI_PRIVATE_X963_B64")
            // Uses the original Security.framework ECDSA sign/verify self-test.
            // No Keychain persistence, bundle lookup or staged identity fallback.
            _ = try CPAccessoryIdentity(certificateChain: chain,
                                        leafCertificate: leaf,
                                        privateKeyX963: key)
            print("MFi identity format and leaf certificate/private key pairing self-test passed.")
        } catch CheckFailure.invalidBinding(let name) {
            fputs("Required secret missing or invalid Base64: " + name + "\n", stderr)
            exit(1)
        } catch {
            fputs("MFi identity self-test failed; inspect the authorized credential configuration privately.\n", stderr)
            exit(1)
        }
    }
}
