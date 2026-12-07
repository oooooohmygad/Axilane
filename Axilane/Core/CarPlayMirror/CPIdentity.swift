import Foundation
import CryptoKit
import Security

/// CarPlay 配件身份：苹果签发的配件证书链 + 对应 EC P-256 私钥（X9.63 编码 97 字节）。
/// 同机 CarPlay 的配件认证（iAP2 0xAA00-0xAA05 与 RTSP /auth-setup）都依赖这份身份。
///
/// 来源优先级：
/// 1. Keychain（首次导入后持久化）
/// 2. App 内置资源 Certificate.p7b / Leaf.cer / Private.x963
/// 3. 「文件」App → Axilane → IdentityImport/ 目录下的三件套（导入后删除私钥暂存）
struct CPAccessoryIdentity {

    let certificateChain: Data
    let leafCertificate: Data
    private let key: SecKey

    enum IdentityError: LocalizedError, CustomStringConvertible {
        case missing(String)
        case invalid(String)
        case security(String, Int32)

        var errorDescription: String? {
            switch self {
            case .missing(let what): return "缺少配件身份：\(what)"
            case .invalid(let what): return "配件身份无效：\(what)"
            case .security(let what, let code): return "\(what)失败（OSStatus \(code)）"
            }
        }
        var description: String { errorDescription ?? "身份错误" }
    }

    init(certificateChain: Data, leafCertificate: Data, privateKey: SecKey) throws {
        guard !certificateChain.isEmpty, certificateChain.count <= 65536 else {
            throw IdentityError.invalid("证书链长度")
        }
        guard let certificate = SecCertificateCreateWithData(nil, leafCertificate as CFData) else {
            throw IdentityError.invalid("叶子证书 DER")
        }
        guard let publicKey = SecCertificateCopyKey(certificate) else {
            throw IdentityError.invalid("叶子证书公钥")
        }
        self.certificateChain = certificateChain
        self.leafCertificate = leafCertificate
        self.key = privateKey
        // 自检：证书公钥必须与私钥配对
        let challenge = Data(repeating: 0x5a, count: 32)
        do {
            let signature = try sign(challenge: challenge)
            var error: Unmanaged<CFError>?
            guard SecKeyVerifySignature(publicKey, .ecdsaSignatureRFC4754,
                                        challenge as CFData, signature as CFData, &error) else {
                throw IdentityError.invalid("证书与私钥不配对")
            }
        } catch let error as IdentityError { throw error }
        catch { throw IdentityError.invalid("签名自检失败") }
    }

    init(certificateChain: Data, leafCertificate: Data, privateKeyX963: Data) throws {
        guard privateKeyX963.count == 97, privateKeyX963.first == 0x04 else {
            throw IdentityError.invalid("X9.63 私钥编码（应为 97 字节 P-256）")
        }
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(privateKeyX963 as CFData, [
            kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass: kSecAttrKeyClassPrivate,
            kSecAttrKeySizeInBits: 256,
        ] as CFDictionary, &error) else {
            throw error?.takeRetainedValue() ?? IdentityError.invalid("私钥解码")
        }
        try self.init(certificateChain: certificateChain, leafCertificate: leafCertificate, privateKey: key)
    }

    /// MFi 认证签名：ECDSA RFC4754，对 32 字节挑战签名。
    func sign(challenge: Data) throws -> Data {
        guard challenge.count == 32 else { throw IdentityError.invalid("挑战长度") }
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(key, .ecdsaSignatureRFC4754,
                                                    challenge as CFData, &error) else {
            throw error?.takeRetainedValue() ?? IdentityError.invalid("ECDSA 签名")
        }
        return signature as Data
    }

    // MARK: - 持久化

    private static let service = "com.hanlin.axilane.cp.identity.v1"
    private static let chainAccount = "certificate-chain"
    private static let leafAccount = "leaf-certificate"
    private static let keyAccount = "private-key-x963"
    // One record prevents a partial update from mixing different certificate/key sets.
    private static let identityAccount = "identity-record-v2"
    private static let loadLock = NSRecursiveLock()

    static let importInstructions = "请将 certificate.p7b、leaf.cer、private.x963 放入「文件」App → 我的 iPhone → Axilane → IdentityImport/。"

    static func prepareImportDirectory() {
        guard let directory = try? stagingDirectory() else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    static func load() throws -> CPAccessoryIdentity {
        loadLock.lock()
        defer { loadLock.unlock() }
        let directory = try stagingDirectory()
        let present = stagedNames.filter { FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path) }
        // Explicit complete import can replace a stale or corrupt Keychain record.
        if present.count == stagedNames.count, let (chain, leaf, keyData) = try readStagedIdentity(at: directory) {
            let identity = try CPAccessoryIdentity(certificateChain: chain, leafCertificate: leaf, privateKeyX963: keyData)
            try persist(chain: chain, leaf: leaf, key: keyData)
            // Only remove staged files AFTER validation, persistence and readback.
            for name in ["private.x963", "certificate.p7b", "leaf.cer"] {
                try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
            }
            return identity
        }
        if let (chain, leaf, keyData) = try readKeychain() {
            return try CPAccessoryIdentity(certificateChain: chain, leafCertificate: leaf, privateKeyX963: keyData)
        }
        if !present.isEmpty {
            // Report the exact missing names. Never consume an incomplete set.
            _ = try readStagedIdentity(at: directory)
        }
        if let (chain, leaf, keyData) = readBundle() {
            let identity = try CPAccessoryIdentity(certificateChain: chain, leafCertificate: leaf, privateKeyX963: keyData)
            try persist(chain: chain, leaf: leaf, key: keyData)
            return identity
        }
        throw IdentityError.missing("未找到身份。" + importInstructions)
    }

    static func deleteStoredIdentity() {
        loadLock.lock()
        defer { loadLock.unlock() }
        for account in [identityAccount, chainAccount, leafAccount, keyAccount] {
            SecItemDelete(query(account: account, returnData: false) as CFDictionary)
        }
    }

    static func hasIdentity() -> Bool {
        loadLock.lock()
        defer { loadLock.unlock() }
        return (try? readKeychain()) != nil || readBundle() != nil || hasStagedFiles()
    }

    private static let stagedNames = ["certificate.p7b", "leaf.cer", "private.x963"]

    static func hasStagedFiles() -> Bool {
        guard let directory = try? stagingDirectory() else { return false }
        return stagedNames.contains { FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path) }
    }

    /// File presence only. Do not reveal credential content in diagnostics.
    static func diagnosticSummary() -> String {
        loadLock.lock()
        defer { loadLock.unlock() }
        let build = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "?"
        let directory = try? stagingDirectory()
        let staged = stagedNames.filter { name in
            guard let directory else { return false }
            return FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path)
        }.count
        let stored: String
        do { stored = try readKeychain() == nil ? "空" : "已有" }
        catch { stored = "读取异常" }
        return "构建 \(build) · Keychain \(stored) · 导入目录 \(staged)/3"
    }

    private static func query(account: String, returnData: Bool) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if returnData {
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
        }
        return query
    }

    private static func readAccount(_ account: String) throws -> Data? {
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query(account: account, returnData: true) as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw IdentityError.security("配件身份 Keychain 读取", status) }
        guard let data = item as? Data, !data.isEmpty else { throw IdentityError.invalid("Keychain 记录为空或格式错误") }
        return data
    }

    private static func readKeychain() throws -> (Data, Data, Data)? {
        if let record = try readAccount(identityAccount) {
            guard let values = try? PropertyListDecoder().decode([String: Data].self, from: record),
                  let chain = values[chainAccount], let leaf = values[leafAccount], let key = values[keyAccount] else {
                throw IdentityError.invalid("Keychain 身份记录不完整；请重新导入")
            }
            return (chain, leaf, key)
        }
        // Read-only compatibility with the previous three-account layout.
        let chain = try readAccount(chainAccount)
        let leaf = try readAccount(leafAccount)
        let key = try readAccount(keyAccount)
        if let chain, let leaf, let key { return (chain, leaf, key) }
        if chain != nil || leaf != nil || key != nil {
            throw IdentityError.invalid("旧 Keychain 身份记录不完整；请重新导入")
        }
        return nil
    }

    private static func persist(chain: Data, leaf: Data, key: Data) throws {
        let record = try PropertyListEncoder().encode([chainAccount: chain, leafAccount: leaf, keyAccount: key])
        let selector = query(account: identityAccount, returnData: false)
        var add = selector
        add[kSecValueData as String] = record
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        // CarPlay identity is app-local; do not depend on a Widget shared group
        // that may be missing after independent signing.
        var status = SecItemAdd(add as CFDictionary, nil)
        if status == errSecDuplicateItem {
            status = SecItemUpdate(selector as CFDictionary, [kSecValueData as String: record] as CFDictionary)
        }
        guard status == errSecSuccess else {
            throw IdentityError.security("配件身份 Keychain 保存", status)
        }
        guard let (savedChain, savedLeaf, savedKey) = try readKeychain(),
              savedChain == chain, savedLeaf == leaf, savedKey == key else {
            throw IdentityError.invalid("Keychain 回读校验失败；导入文件已保留")
        }
        // The original cryptographic pairing check still applies to the stored bytes.
        _ = try CPAccessoryIdentity(certificateChain: savedChain, leafCertificate: savedLeaf, privateKeyX963: savedKey)
    }

    private static func readBundle() -> (Data, Data, Data)? {
        guard let chainURL = Bundle.main.url(forResource: "certificate", withExtension: "p7b"),
              let leafURL = Bundle.main.url(forResource: "leaf", withExtension: "cer"),
              let keyURL = Bundle.main.url(forResource: "private", withExtension: "x963"),
              let chain = try? Data(contentsOf: chainURL),
              let leaf = try? Data(contentsOf: leafURL),
              let key = try? Data(contentsOf: keyURL) else { return nil }
        return (chain, leaf, key)
    }

    private static func stagingDirectory() throws -> URL {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            throw IdentityError.missing("沙盒文档目录")
        }
        return documents.appendingPathComponent("IdentityImport", isDirectory: true)
    }

    /// Read staged input without deleting or printing it. Called by local import only.
    static func readStagedIdentity(at directory: URL) throws -> (Data, Data, Data)? {
        let urls = stagedNames.map { directory.appendingPathComponent($0) }
        let missing = zip(stagedNames, urls).compactMap { pair in
            FileManager.default.fileExists(atPath: pair.1.path) ? nil : pair.0
        }
        if missing.count == stagedNames.count { return nil }
        guard missing.isEmpty else {
            throw IdentityError.invalid("IdentityImport 缺少文件：" + missing.joined(separator: "、"))
        }
        var values: [Data] = []
        for (name, url) in zip(stagedNames, urls) {
            guard let bytes = try? Data(contentsOf: url), !bytes.isEmpty else {
                throw IdentityError.invalid("IdentityImport 文件无法读取或为空：" + name)
            }
            values.append(bytes)
        }
        return (values[0], values[1], values[2])
    }
}
