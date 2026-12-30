import CoreGraphics
import CoreImage
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Persistent Ed25519 Identity, X25519 + HKDF-SHA256 + ChaCha20-Poly1305 E2EE & QR Pairing

public enum SynapseCryptoError: Error, Sendable, Equatable, LocalizedError {
    case invalidKeyMaterial(String)
    case invalidSignatureFormat
    case signatureVerificationFailed
    case aeadOpenFailed(String)
    case invalidPairingToken(String)
    case pairingTokenExpired
    case fingerprintMismatch
    case qrGenerationFailed

    public var errorDescription: String? {
        switch self {
        case .invalidKeyMaterial(let detail): return "Invalid cryptographic key material: \(detail)"
        case .invalidSignatureFormat: return "Signature must be a full 64-byte Ed25519 signature (128 hex chars)."
        case .signatureVerificationFailed: return "Ed25519 signature verification failed."
        case .aeadOpenFailed(let detail): return "AEAD decryption failed: \(detail)"
        case .invalidPairingToken(let detail): return "Invalid pairing token: \(detail)"
        case .pairingTokenExpired: return "Pairing token has expired."
        case .fingerprintMismatch: return "Peer SHA-256 fingerprint does not match signing public key."
        case .qrGenerationFailed: return "Failed to generate CoreImage QR code."
        }
    }
}

public enum SynapseHex {
    public static func encode(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    public static func decode(_ hex: String) -> Data? {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count % 2 == 0 else { return nil }
        var out = Data()
        out.reserveCapacity(cleaned.count / 2)
        var idx = cleaned.startIndex
        while idx < cleaned.endIndex {
            let next = cleaned.index(idx, offsetBy: 2)
            guard let byte = UInt8(cleaned[idx..<next], radix: 16) else { return nil }
            out.append(byte)
            idx = next
        }
        return out
    }

    public static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func base64URLDecode(_ string: String) -> Data? {
        var b64 = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = b64.count % 4
        if remainder > 0 {
            b64 += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: b64)
    }
}

/// Persistent Ed25519 signing identity + X25519 key-agreement identity backed by SecretStoreProtocol (macOS Keychain).
public struct NodeIdentity: Sendable {
    public static let signingKeyAccount = "node.identity.ed25519"
    public static let agreementKeyAccount = "node.identity.x25519"

    public let signingKey: Curve25519.Signing.PrivateKey
    public let agreementKey: Curve25519.KeyAgreement.PrivateKey

    public var publicKey: Curve25519.Signing.PublicKey { signingKey.publicKey }
    public var agreementPublicKey: Curve25519.KeyAgreement.PublicKey { agreementKey.publicKey }

    public var publicKeyHex: String { SynapseHex.encode(publicKey.rawRepresentation) }
    public var agreementPublicKeyHex: String { SynapseHex.encode(agreementPublicKey.rawRepresentation) }

    public var fingerprintSha256: String {
        let digest = SHA256.hash(data: publicKey.rawRepresentation)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public var shortFingerprint: String {
        String(fingerprintSha256.prefix(16))
    }

    public init(
        signingKey: Curve25519.Signing.PrivateKey,
        agreementKey: Curve25519.KeyAgreement.PrivateKey
    ) {
        self.signingKey = signingKey
        self.agreementKey = agreementKey
    }

    public static func ephemeral() -> NodeIdentity {
        NodeIdentity(
            signingKey: Curve25519.Signing.PrivateKey(),
            agreementKey: Curve25519.KeyAgreement.PrivateKey()
        )
    }

    public static func loadOrCreate(secretStore: SecretStoreProtocol = KeychainSecretStore()) throws -> NodeIdentity {
        let signKey: Curve25519.Signing.PrivateKey
        if let rawB64 = secretStore.getSecret(account: signingKeyAccount),
           let raw = Data(base64Encoded: rawB64),
           let loaded = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) {
            signKey = loaded
        } else {
            signKey = Curve25519.Signing.PrivateKey()
            try secretStore.setSecret(signKey.rawRepresentation.base64EncodedString(), account: signingKeyAccount)
        }

        let agreeKey: Curve25519.KeyAgreement.PrivateKey
        if let rawB64 = secretStore.getSecret(account: agreementKeyAccount),
           let raw = Data(base64Encoded: rawB64),
           let loaded = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: raw) {
            agreeKey = loaded
        } else {
            agreeKey = Curve25519.KeyAgreement.PrivateKey()
            try secretStore.setSecret(agreeKey.rawRepresentation.base64EncodedString(), account: agreementKeyAccount)
        }

        return NodeIdentity(signingKey: signKey, agreementKey: agreeKey)
    }

    public static func signingPublicKey(fromHex hex: String) throws -> Curve25519.Signing.PublicKey {
        guard let data = SynapseHex.decode(hex), data.count == 32 else {
            throw SynapseCryptoError.invalidKeyMaterial("Ed25519 public key must be 32 bytes hex")
        }
        return try Curve25519.Signing.PublicKey(rawRepresentation: data)
    }

    public static func agreementPublicKey(fromHex hex: String) throws -> Curve25519.KeyAgreement.PublicKey {
        guard let data = SynapseHex.decode(hex), data.count == 32 else {
            throw SynapseCryptoError.invalidKeyMaterial("X25519 public key must be 32 bytes hex")
        }
        return try Curve25519.KeyAgreement.PublicKey(rawRepresentation: data)
    }

    public static func sha256Fingerprint(for publicKey: Curve25519.Signing.PublicKey) -> String {
        SHA256.hash(data: publicKey.rawRepresentation).map { String(format: "%02x", $0) }.joined()
    }

    /// Produces a full 64-byte (128 hex char) Ed25519 signature prefixed with `ed25519:`.
    public static func sign(_ payload: Data, with privateKey: Curve25519.Signing.PrivateKey) throws -> String {
        let sig = try privateKey.signature(for: payload)
        guard sig.count == 64 else {
            throw SynapseCryptoError.invalidSignatureFormat
        }
        return "ed25519:\(SynapseHex.encode(sig))"
    }

    /// Verifies a full 64-byte Ed25519 signature strictly (rejects truncated signatures).
    public static func verify(payload: Data, signatureHex: String, publicKey: Curve25519.Signing.PublicKey) -> Bool {
        let rawHex = signatureHex.hasPrefix("ed25519:")
            ? String(signatureHex.dropFirst("ed25519:".count))
            : signatureHex
        guard rawHex.count == 128, let sigData = SynapseHex.decode(rawHex), sigData.count == 64 else {
            return false
        }
        return publicKey.isValidSignature(sigData, for: payload)
    }
}

// MARK: - E2EE Sealed Wire Payload (X25519 + HKDF-SHA256 + ChaCha20-Poly1305)

public struct SealedPayload: Codable, Sendable, Equatable {
    public static let algorithmName = "x25519-hkdf-sha256-chacha20poly1305"
    public static let groupAlgorithmName = "hkdf-sha256-chacha20poly1305"

    public let algorithm: String
    public let ephemeralPublicKeyHex: String
    public let saltHex: String
    public let nonceHex: String
    public let combinedBoxHex: String
    public let recipientFingerprint: String

    enum CodingKeys: String, CodingKey {
        case algorithm
        case ephemeralPublicKeyHex = "ephemeral_public_key_hex"
        case saltHex = "salt_hex"
        case nonceHex = "nonce_hex"
        case combinedBoxHex = "combined_box_hex"
        case recipientFingerprint = "recipient_fingerprint"
    }

    public init(
        algorithm: String,
        ephemeralPublicKeyHex: String,
        saltHex: String,
        nonceHex: String,
        combinedBoxHex: String,
        recipientFingerprint: String
    ) {
        self.algorithm = algorithm
        self.ephemeralPublicKeyHex = ephemeralPublicKeyHex
        self.saltHex = saltHex
        self.nonceHex = nonceHex
        self.combinedBoxHex = combinedBoxHex
        self.recipientFingerprint = recipientFingerprint
    }
}

public enum SynapseAEAD {
    private static let hkdfInfo = Data("ferro-synapse-e2ee-v1".utf8)

    /// Seals plaintext to a peer's X25519 public key using ephemeral X25519 + HKDF-SHA256 + ChaCha20-Poly1305.
    public static func seal(
        plaintext: Data,
        recipientAgreementPublicKey: Curve25519.KeyAgreement.PublicKey,
        recipientFingerprint: String = "",
        aad: Data = Data()
    ) throws -> SealedPayload {
        let ephemeral = Curve25519.KeyAgreement.PrivateKey()
        let shared = try ephemeral.sharedSecretFromKeyAgreement(with: recipientAgreementPublicKey)
        let salt = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        let symKey = shared.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: salt,
            sharedInfo: hkdfInfo,
            outputByteCount: 32
        )
        let nonce = ChaChaPoly.Nonce()
        let box = try ChaChaPoly.seal(plaintext, using: symKey, nonce: nonce, authenticating: aad)
        let fp = recipientFingerprint.isEmpty
            ? SHA256.hash(data: recipientAgreementPublicKey.rawRepresentation).prefix(8).map { String(format: "%02x", $0) }.joined()
            : recipientFingerprint

        return SealedPayload(
            algorithm: SealedPayload.algorithmName,
            ephemeralPublicKeyHex: SynapseHex.encode(ephemeral.publicKey.rawRepresentation),
            saltHex: SynapseHex.encode(salt),
            nonceHex: SynapseHex.encode(Data(nonce)),
            combinedBoxHex: SynapseHex.encode(box.combined),
            recipientFingerprint: fp
        )
    }

    /// Decrypts a peer-sealed payload using the recipient's X25519 private key. Fails closed on any tampering.
    public static func open(
        sealed: SealedPayload,
        recipientAgreementKey: Curve25519.KeyAgreement.PrivateKey,
        aad: Data = Data()
    ) throws -> Data {
        guard sealed.algorithm == SealedPayload.algorithmName else {
            throw SynapseCryptoError.aeadOpenFailed("Unsupported algorithm \(sealed.algorithm)")
        }
        guard let ephData = SynapseHex.decode(sealed.ephemeralPublicKeyHex),
              let salt = SynapseHex.decode(sealed.saltHex),
              let combined = SynapseHex.decode(sealed.combinedBoxHex) else {
            throw SynapseCryptoError.aeadOpenFailed("Malformed hex encoding in sealed payload")
        }
        let ephPub = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: ephData)
        let shared = try recipientAgreementKey.sharedSecretFromKeyAgreement(with: ephPub)
        let symKey = shared.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: salt,
            sharedInfo: hkdfInfo,
            outputByteCount: 32
        )
        let box = try ChaChaPoly.SealedBox(combined: combined)
        return try ChaChaPoly.open(box, using: symKey, authenticating: aad)
    }

    /// Derives a scoped symmetric channel key for blind-relay group E2EE (e.g. NATS / agent-bus room).
    public static func deriveChannelKey(masterSecret: Data, channel: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: masterSecret),
            salt: Data("ferro-synapse-channel-salt".utf8),
            info: Data("channel:\(channel)".utf8),
            outputByteCount: 32
        )
    }

    public static func sealForChannel(
        plaintext: Data,
        channelKey: SymmetricKey,
        channel: String
    ) throws -> SealedPayload {
        let salt = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        let msgKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: channelKey,
            salt: salt,
            info: Data("ferro-synapse-msg:\(channel)".utf8),
            outputByteCount: 32
        )
        let nonce = ChaChaPoly.Nonce()
        let aad = Data(channel.utf8)
        let box = try ChaChaPoly.seal(plaintext, using: msgKey, nonce: nonce, authenticating: aad)
        let fp = Blake3Hasher.hashHex(channel, length: 8)
        return SealedPayload(
            algorithm: SealedPayload.groupAlgorithmName,
            ephemeralPublicKeyHex: "",
            saltHex: SynapseHex.encode(salt),
            nonceHex: SynapseHex.encode(Data(nonce)),
            combinedBoxHex: SynapseHex.encode(box.combined),
            recipientFingerprint: fp
        )
    }

    public static func openForChannel(
        sealed: SealedPayload,
        channelKey: SymmetricKey,
        channel: String
    ) throws -> Data {
        guard sealed.algorithm == SealedPayload.groupAlgorithmName else {
            throw SynapseCryptoError.aeadOpenFailed("Unsupported group algorithm \(sealed.algorithm)")
        }
        guard let salt = SynapseHex.decode(sealed.saltHex),
              let combined = SynapseHex.decode(sealed.combinedBoxHex) else {
            throw SynapseCryptoError.aeadOpenFailed("Malformed hex encoding in group sealed payload")
        }
        let msgKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: channelKey,
            salt: salt,
            info: Data("ferro-synapse-msg:\(channel)".utf8),
            outputByteCount: 32
        )
        let box = try ChaChaPoly.SealedBox(combined: combined)
        return try ChaChaPoly.open(box, using: msgKey, authenticating: Data(channel.utf8))
    }
}

// MARK: - Trusted Peers, Signed Pairing Tokens (`ferro-synapse://pair?...`) & CoreImage QR Codes

public struct TrustedPeer: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public var displayName: String
    public let signingPublicKeyHex: String
    public let agreementPublicKeyHex: String
    public let fingerprintSha256: String
    public var allowedRings: [Int]
    public var endpoint: String?
    public let addedAt: Date
    public var verifiedAt: Date?

    public init(
        id: String,
        displayName: String,
        signingPublicKeyHex: String,
        agreementPublicKeyHex: String,
        fingerprintSha256: String,
        allowedRings: [Int] = [1, 2],
        endpoint: String? = nil,
        addedAt: Date = Date(),
        verifiedAt: Date? = Date()
    ) {
        self.id = id
        self.displayName = displayName
        self.signingPublicKeyHex = signingPublicKeyHex
        self.agreementPublicKeyHex = agreementPublicKeyHex
        self.fingerprintSha256 = fingerprintSha256
        self.allowedRings = allowedRings
        self.endpoint = endpoint
        self.addedAt = addedAt
        self.verifiedAt = verifiedAt
    }

    public var shortFingerprint: String {
        String(fingerprintSha256.prefix(16))
    }

    public func signingPublicKey() throws -> Curve25519.Signing.PublicKey {
        try NodeIdentity.signingPublicKey(fromHex: signingPublicKeyHex)
    }

    public func agreementPublicKey() throws -> Curve25519.KeyAgreement.PublicKey {
        try NodeIdentity.agreementPublicKey(fromHex: agreementPublicKeyHex)
    }
}

public struct PairingTokenPayload: Codable, Sendable, Equatable {
    public let version: Int
    public let nodeId: String
    public let displayName: String
    public let signingPublicKeyHex: String
    public let agreementPublicKeyHex: String
    public let fingerprintSha256: String
    public let channel: String
    public let endpoint: String?
    public let issuedAtEpoch: Int64
    public let expiresAtEpoch: Int64

    enum CodingKeys: String, CodingKey {
        case version, channel, endpoint
        case nodeId = "node_id"
        case displayName = "display_name"
        case signingPublicKeyHex = "signing_public_key_hex"
        case agreementPublicKeyHex = "agreement_public_key_hex"
        case fingerprintSha256 = "fingerprint_sha256"
        case issuedAtEpoch = "issued_at_epoch"
        case expiresAtEpoch = "expires_at_epoch"
    }
}

public enum SynapsePairing {
    public static let scheme = "ferro-synapse"

    public static func createPairingToken(
        identity: NodeIdentity,
        displayName: String,
        channel: String,
        endpoint: String? = nil,
        ttlSeconds: TimeInterval = 600,
        now: Date = Date()
    ) throws -> String {
        let issued = Int64(now.timeIntervalSince1970)
        let expires = Int64(now.addingTimeInterval(ttlSeconds).timeIntervalSince1970)
        let payload = PairingTokenPayload(
            version: 1,
            nodeId: identity.shortFingerprint,
            displayName: displayName,
            signingPublicKeyHex: identity.publicKeyHex,
            agreementPublicKeyHex: identity.agreementPublicKeyHex,
            fingerprintSha256: identity.fingerprintSha256,
            channel: channel,
            endpoint: endpoint,
            issuedAtEpoch: issued,
            expiresAtEpoch: expires
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let payloadData = try encoder.encode(payload)
        let sigFull = try NodeIdentity.sign(payloadData, with: identity.signingKey)
        let sigRawHex = String(sigFull.dropFirst("ed25519:".count))

        var comps = URLComponents()
        comps.scheme = scheme
        comps.host = "pair"
        comps.queryItems = [
            URLQueryItem(name: "data", value: SynapseHex.base64URLEncode(payloadData)),
            URLQueryItem(name: "sig", value: sigRawHex),
            URLQueryItem(name: "fp", value: identity.fingerprintSha256),
        ]
        guard let urlString = comps.string else {
            throw SynapseCryptoError.invalidPairingToken("Unable to encode URL components")
        }
        return urlString
    }

    public static func verifyPairingToken(_ urlString: String, now: Date = Date()) throws -> PairingTokenPayload {
        guard let comps = URLComponents(string: urlString),
              comps.scheme == scheme,
              comps.host == "pair" else {
            throw SynapseCryptoError.invalidPairingToken("Expected ferro-synapse://pair?...")
        }
        let items = Dictionary(uniqueKeysWithValues: (comps.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        guard let dataB64 = items["data"], !dataB64.isEmpty,
              let sigHex = items["sig"], sigHex.count == 128,
              let fp = items["fp"], fp.count == 64 else {
            throw SynapseCryptoError.invalidPairingToken("Missing or malformed data/sig/fp query parameters")
        }
        guard let payloadData = SynapseHex.base64URLDecode(dataB64) else {
            throw SynapseCryptoError.invalidPairingToken("Malformed base64url payload")
        }
        let payload = try JSONDecoder().decode(PairingTokenPayload.self, from: payloadData)
        guard payload.version == 1 else {
            throw SynapseCryptoError.invalidPairingToken("Unsupported pairing token version \(payload.version)")
        }
        let nowEpoch = Int64(now.timeIntervalSince1970)
        guard payload.expiresAtEpoch >= nowEpoch else {
            throw SynapseCryptoError.pairingTokenExpired
        }
        let pubKey = try NodeIdentity.signingPublicKey(fromHex: payload.signingPublicKeyHex)
        let computedFp = NodeIdentity.sha256Fingerprint(for: pubKey)
        guard computedFp == payload.fingerprintSha256, computedFp == fp else {
            throw SynapseCryptoError.fingerprintMismatch
        }
        guard NodeIdentity.verify(payload: payloadData, signatureHex: "ed25519:\(sigHex)", publicKey: pubKey) else {
            throw SynapseCryptoError.signatureVerificationFailed
        }
        return payload
    }

    /// Completes a mutual pairing handshake, verifying the remote token and producing a `TrustedPeer`.
    public static func completeHandshake(tokenURL: String, now: Date = Date()) throws -> TrustedPeer {
        let verified = try verifyPairingToken(tokenURL, now: now)
        // Confirm agreement public key is valid 32-byte X25519 material
        _ = try NodeIdentity.agreementPublicKey(fromHex: verified.agreementPublicKeyHex)
        return TrustedPeer(
            id: verified.nodeId,
            displayName: verified.displayName,
            signingPublicKeyHex: verified.signingPublicKeyHex,
            agreementPublicKeyHex: verified.agreementPublicKeyHex,
            fingerprintSha256: verified.fingerprintSha256,
            allowedRings: [1, 2],
            endpoint: verified.endpoint,
            addedAt: now,
            verifiedAt: now
        )
    }

    /// Generates a crisp nearest-neighbor QR code `CGImage` via CoreImage `CIQRCodeGenerator`.
    public static func generateQRCodeCGImage(for content: String, size: CGFloat = 256) -> CGImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(content.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let outputImage = filter.outputImage else { return nil }

        let extent = outputImage.extent
        let scale = max(1.0, min(size / extent.width, size / extent.height))
        let transformed = outputImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext(options: [.useSoftwareRenderer: false])
        return context.createCGImage(transformed, from: transformed.extent)
    }

    /// Generates PNG bytes for a QR code `CGImage`.
    public static func generateQRCodePNGData(for content: String, size: CGFloat = 256) -> Data? {
        guard let cgImage = generateQRCodeCGImage(for: content, size: size) else { return nil }
        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else { return nil }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutableData as Data
    }
}
