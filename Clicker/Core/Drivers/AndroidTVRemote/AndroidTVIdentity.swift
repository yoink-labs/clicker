import CryptoKit
import Foundation
import Security

enum AndroidTVIdentityError: LocalizedError, Equatable, Sendable {
    case keychain(String)

    var errorDescription: String? {
        switch self {
        case .keychain(let reason): "Couldn't set up Clicker's Google TV identity: \(reason)"
        }
    }
}

/// Clicker's TLS client identity for Google TV: an RSA-2048 key and a
/// self-signed `CN=Clicker` certificate, both in the Keychain. The TV trusts
/// this certificate once the pairing code is entered, so it must survive
/// launches. Separate from the ADB key.
final class AndroidTVIdentity: @unchecked Sendable {
    static let defaultTag = "com.yoinklabs.clicker.androidtv.identity"
    static let commonName = "Clicker"

    let privateKey: SecKey
    let certificate: SecCertificate
    let identity: SecIdentity
    let publicComponents: RSAPublicComponents

    /// DER of the certificate.
    var certificateData: Data { SecCertificateCopyData(certificate) as Data }

    /// SHA-256 of the certificate, hex. Used to remember which identity a TV
    /// was paired with.
    var fingerprint: String {
        SHA256.hash(data: certificateData).map { String(format: "%02x", $0) }.joined()
    }

    private init(privateKey: SecKey, certificate: SecCertificate, identity: SecIdentity) throws {
        guard let publicKey = SecKeyCopyPublicKey(privateKey) else {
            throw AndroidTVIdentityError.keychain("No public key.")
        }
        self.privateKey = privateKey
        self.certificate = certificate
        self.identity = identity
        self.publicComponents = try RSAPublicComponents(publicKey: publicKey)
    }

    static func loadOrCreate(tag: String = defaultTag) throws -> AndroidTVIdentity {
        if let key = loadKey(tag: tag), let certificate = loadCertificate(tag: tag),
           certificateMatches(certificate, key: key),
           let identity = loadIdentity(matching: certificate) {
            return try AndroidTVIdentity(privateKey: key, certificate: certificate, identity: identity)
        }

        // Anything partial or mismatched is thrown away and rebuilt.
        delete(tag: tag)
        let key = try createKey(tag: tag)
        let certificate = try makeCertificate(for: key)
        try store(certificate, tag: tag)
        guard let identity = loadIdentity(matching: certificate) else {
            delete(tag: tag)
            throw AndroidTVIdentityError.keychain("The Keychain didn't pair the key with its certificate.")
        }
        return try AndroidTVIdentity(privateKey: key, certificate: certificate, identity: identity)
    }

    /// Removes the key, the certificate and so the identity.
    static func delete(tag: String = defaultTag) {
        SecItemDelete([
            kSecClass as String: kSecClassCertificate,
            kSecAttrLabel as String: tag
        ] as CFDictionary)
        SecItemDelete([
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: Data(tag.utf8),
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA
        ] as CFDictionary)
    }

    // MARK: - Certificate

    /// Builds and signs the certificate. Valid from yesterday (clock skew)
    /// for 30 years; the TV doesn't check dates on the client certificate in
    /// known implementations, but a sane window costs nothing.
    static func makeCertificate(for privateKey: SecKey, now: Date = .now) throws -> SecCertificate {
        guard let publicKey = SecKeyCopyPublicKey(privateKey) else {
            throw AndroidTVIdentityError.keychain("No public key.")
        }
        var error: Unmanaged<CFError>?
        guard let pkcs1 = SecKeyCopyExternalRepresentation(publicKey, &error) as Data? else {
            throw AndroidTVIdentityError.keychain(
                error?.takeRetainedValue().localizedDescription ?? "Couldn't export the public key."
            )
        }

        var serial = Data(count: 16)
        let status = serial.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, 16, buffer.baseAddress!)
        }
        guard status == errSecSuccess else {
            throw AndroidTVIdentityError.keychain("No random bytes.")
        }
        serial[0] &= 0x7F  // positive
        serial[0] |= 0x01  // and never leading-zero trimmed to nothing

        let tbs = SelfSignedCertificate.tbsCertificate(
            commonName: commonName,
            publicKey: pkcs1,
            serial: serial,
            notBefore: now.addingTimeInterval(-86_400),
            notAfter: now.addingTimeInterval(30 * 365 * 86_400)
        )
        let algorithm = SecKeyAlgorithm.rsaSignatureMessagePKCS1v15SHA256
        guard SecKeyIsAlgorithmSupported(privateKey, .sign, algorithm) else {
            throw AndroidTVIdentityError.keychain("The key can't sign with SHA-256.")
        }
        guard let signature = SecKeyCreateSignature(privateKey, algorithm, tbs as CFData, &error) as Data? else {
            throw AndroidTVIdentityError.keychain(
                error?.takeRetainedValue().localizedDescription ?? "Couldn't sign the certificate."
            )
        }
        let der = SelfSignedCertificate.certificate(tbs: tbs, signature: signature)
        guard let certificate = SecCertificateCreateWithData(nil, der as CFData) else {
            throw AndroidTVIdentityError.keychain("The certificate didn't parse.")
        }
        return certificate
    }

    private static func certificateMatches(_ certificate: SecCertificate, key: SecKey) -> Bool {
        guard let certificateKey = SecCertificateCopyKey(certificate),
              let publicKey = SecKeyCopyPublicKey(key),
              let a = try? RSAPublicComponents(publicKey: certificateKey),
              let b = try? RSAPublicComponents(publicKey: publicKey)
        else {
            return false
        }
        return a == b
    }

    // MARK: - Keychain

    private static func loadKey(tag: String) -> SecKey? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: Data(tag.utf8),
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
            kSecReturnRef as String: true
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let item, CFGetTypeID(item) == SecKeyGetTypeID()
        else {
            return nil
        }
        return (item as! SecKey)
    }

    private static func createKey(tag: String) throws -> SecKey {
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 2048,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrApplicationTag as String: Data(tag.utf8),
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            ]
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else {
            throw AndroidTVIdentityError.keychain(
                error?.takeRetainedValue().localizedDescription ?? "Couldn't create a key."
            )
        }
        return key
    }

    private static func loadCertificate(tag: String) -> SecCertificate? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassCertificate,
            kSecAttrLabel as String: tag,
            kSecReturnRef as String: true
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let item, CFGetTypeID(item) == SecCertificateGetTypeID()
        else {
            return nil
        }
        return (item as! SecCertificate)
    }

    private static func store(_ certificate: SecCertificate, tag: String) throws {
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassCertificate,
            kSecValueRef as String: certificate,
            kSecAttrLabel as String: tag,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess || status == errSecDuplicateItem else {
            throw AndroidTVIdentityError.keychain("Couldn't save the certificate (\(status)).")
        }
    }

    /// The Keychain forms an identity when a stored certificate's public key
    /// matches a stored private key. Several may exist (other tags, tests), so
    /// pick ours by certificate bytes.
    private static func loadIdentity(matching certificate: SecCertificate) -> SecIdentity? {
        let wanted = SecCertificateCopyData(certificate) as Data
        let query: [String: Any] = [
            kSecClass as String: kSecClassIdentity,
            kSecReturnRef as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        var items: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &items) == errSecSuccess,
              let array = items as? [Any]
        else {
            return nil
        }
        for element in array {
            let ref = element as CFTypeRef
            guard CFGetTypeID(ref) == SecIdentityGetTypeID() else { continue }
            let identity = ref as! SecIdentity
            var candidate: SecCertificate?
            guard SecIdentityCopyCertificate(identity, &candidate) == errSecSuccess,
                  let candidate
            else {
                continue
            }
            if SecCertificateCopyData(candidate) as Data == wanted {
                return identity
            }
        }
        return nil
    }
}
