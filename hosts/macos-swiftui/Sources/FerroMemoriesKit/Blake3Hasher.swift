import Foundation

// MARK: - Pure-Swift Spec-Compliant BLAKE3 (256-bit Digest, Arbitrary Length / Multi-Chunk Merkle Tree)

public struct Blake3Hasher: Sendable {
    public static let blockLength = 64
    public static let chunkLength = 1024
    public static let outLength = 32
    public static let keyLength = 32

    private static let flagChunkStart: UInt32 = 1 << 0
    private static let flagChunkEnd: UInt32 = 1 << 1
    private static let flagParent: UInt32 = 1 << 2
    private static let flagRoot: UInt32 = 1 << 3
    private static let flagKeyedHash: UInt32 = 1 << 4
    private static let flagDeriveKeyContext: UInt32 = 1 << 5
    private static let flagDeriveKeyMaterial: UInt32 = 1 << 6

    private static let iv: [UInt32] = [
        0x6A09_E667, 0xBB67_AE85, 0x3C6E_F372, 0xA54F_F53A,
        0x510E_527F, 0x9B05_688C, 0x1F83_D9AB, 0x5BE0_CD19,
    ]

    private static let msgPermutation: [Int] = [
        2, 6, 3, 10, 7, 0, 4, 13,
        1, 11, 12, 5, 9, 14, 15, 8,
    ]

    private let keyWords: [UInt32]
    private let baseFlags: UInt32
    private var chunkState: ChunkState
    private var cvStack: [[UInt32]] = []

    private struct ChunkState: Sendable {
        var chainingValue: [UInt32]
        var chunkCounter: UInt64
        var block: [UInt8]
        var blockLen: Int
        var blocksCompressed: UInt8
        let flags: UInt32

        init(keyWords: [UInt32], chunkCounter: UInt64, flags: UInt32) {
            self.chainingValue = keyWords
            self.chunkCounter = chunkCounter
            self.block = Array(repeating: 0, count: Blake3Hasher.blockLength)
            self.blockLen = 0
            self.blocksCompressed = 0
            self.flags = flags
        }

        var len: Int {
            Blake3Hasher.blockLength * Int(blocksCompressed) + blockLen
        }

        var startFlag: UInt32 {
            blocksCompressed == 0 ? Blake3Hasher.flagChunkStart : 0
        }

        mutating func update(_ input: ArraySlice<UInt8>) {
            var remaining = input
            while !remaining.isEmpty {
                if blockLen == Blake3Hasher.blockLength {
                    let blockWords = Blake3Hasher.wordsFromLittleEndianBytes(block)
                    chainingValue = Blake3Hasher.first8Words(
                        Blake3Hasher.compress(
                            chainingValue: chainingValue,
                            blockWords: blockWords,
                            counter: chunkCounter,
                            blockLen: UInt32(Blake3Hasher.blockLength),
                            flags: flags | startFlag
                        )
                    )
                    blocksCompressed += 1
                    block = Array(repeating: 0, count: Blake3Hasher.blockLength)
                    blockLen = 0
                }
                let want = Blake3Hasher.blockLength - blockLen
                let take = min(want, remaining.count)
                let sliceEnd = remaining.index(remaining.startIndex, offsetBy: take)
                for (offset, byte) in remaining[remaining.startIndex..<sliceEnd].enumerated() {
                    block[blockLen + offset] = byte
                }
                blockLen += take
                remaining = remaining[sliceEnd...]
            }
        }

        func output() -> Output {
            let blockWords = Blake3Hasher.wordsFromLittleEndianBytes(block)
            return Output(
                inputChainingValue: chainingValue,
                blockWords: blockWords,
                counter: chunkCounter,
                blockLen: UInt32(blockLen),
                flags: flags | startFlag | Blake3Hasher.flagChunkEnd
            )
        }
    }

    private struct Output: Sendable {
        let inputChainingValue: [UInt32]
        let blockWords: [UInt32]
        let counter: UInt64
        let blockLen: UInt32
        let flags: UInt32

        func chainingValue() -> [UInt32] {
            Blake3Hasher.first8Words(
                Blake3Hasher.compress(
                    chainingValue: inputChainingValue,
                    blockWords: blockWords,
                    counter: counter,
                    blockLen: blockLen,
                    flags: flags
                )
            )
        }

        func rootOutputBytes(length: Int) -> [UInt8] {
            var out = [UInt8]()
            out.reserveCapacity(length)
            var outputBlockCounter: UInt64 = 0
            while out.count < length {
                let words = Blake3Hasher.compress(
                    chainingValue: inputChainingValue,
                    blockWords: blockWords,
                    counter: outputBlockCounter,
                    blockLen: blockLen,
                    flags: flags | Blake3Hasher.flagRoot
                )
                for word in words {
                    if out.count >= length { break }
                    out.append(UInt8(truncatingIfNeeded: word))
                    if out.count >= length { break }
                    out.append(UInt8(truncatingIfNeeded: word >> 8))
                    if out.count >= length { break }
                    out.append(UInt8(truncatingIfNeeded: word >> 16))
                    if out.count >= length { break }
                    out.append(UInt8(truncatingIfNeeded: word >> 24))
                }
                outputBlockCounter += 1
            }
            return out
        }
    }

    public init() {
        self.keyWords = Self.iv
        self.baseFlags = 0
        self.chunkState = ChunkState(keyWords: Self.iv, chunkCounter: 0, flags: 0)
    }

    public init(key: Data) {
        precondition(key.count == Self.keyLength, "BLAKE3 key must be exactly 32 bytes")
        let words = Self.wordsFromLittleEndianBytes(Array(key))
        self.keyWords = words
        self.baseFlags = Self.flagKeyedHash
        self.chunkState = ChunkState(keyWords: words, chunkCounter: 0, flags: Self.flagKeyedHash)
    }

    public init(deriveKeyContext context: String) {
        var ctxHasher = Blake3Hasher(keyWords: Self.iv, flags: Self.flagDeriveKeyContext)
        ctxHasher.update(Array(context.utf8))
        let ctxKey = ctxHasher.finalizeBytes(length: Self.keyLength)
        let words = Self.wordsFromLittleEndianBytes(ctxKey)
        self.keyWords = words
        self.baseFlags = Self.flagDeriveKeyMaterial
        self.chunkState = ChunkState(keyWords: words, chunkCounter: 0, flags: Self.flagDeriveKeyMaterial)
    }

    private init(keyWords: [UInt32], flags: UInt32) {
        self.keyWords = keyWords
        self.baseFlags = flags
        self.chunkState = ChunkState(keyWords: keyWords, chunkCounter: 0, flags: flags)
    }

    private mutating func addChunkChainingValue(_ newCV: [UInt32], totalChunks: UInt64) {
        var cv = newCV
        var chunks = totalChunks
        while (chunks & 1) == 0 {
            guard let left = cvStack.popLast() else { break }
            cv = Self.parentCV(left: left, right: cv, keyWords: keyWords, flags: baseFlags)
            chunks >>= 1
        }
        cvStack.append(cv)
    }

    public mutating func update(_ data: Data) {
        update(Array(data))
    }

    public mutating func update(_ string: String) {
        update(Array(string.utf8))
    }

    public mutating func update(_ bytes: [UInt8]) {
        var idx = 0
        while idx < bytes.count {
            if chunkState.len == Self.chunkLength {
                let chunkCV = chunkState.output().chainingValue()
                let totalChunks = chunkState.chunkCounter + 1
                addChunkChainingValue(chunkCV, totalChunks: totalChunks)
                chunkState = ChunkState(keyWords: keyWords, chunkCounter: totalChunks, flags: baseFlags)
            }
            let want = Self.chunkLength - chunkState.len
            let take = min(want, bytes.count - idx)
            chunkState.update(bytes[idx..<(idx + take)])
            idx += take
        }
    }

    public func finalizeBytes(length: Int = outLength) -> [UInt8] {
        var output = chunkState.output()
        var parentNodesRemaining = cvStack.count
        while parentNodesRemaining > 0 {
            parentNodesRemaining -= 1
            output = Self.parentOutput(
                left: cvStack[parentNodesRemaining],
                right: output.chainingValue(),
                keyWords: keyWords,
                flags: baseFlags
            )
        }
        return output.rootOutputBytes(length: length)
    }

    public func finalize() -> Data {
        Data(finalizeBytes(length: Self.outLength))
    }

    public func finalizeHex(length: Int = outLength) -> String {
        finalizeBytes(length: length).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Convenience Static Helpers

    public static func hash(_ data: Data, length: Int = outLength) -> Data {
        var hasher = Blake3Hasher()
        hasher.update(data)
        return Data(hasher.finalizeBytes(length: length))
    }

    public static func hash(_ bytes: [UInt8], length: Int = outLength) -> [UInt8] {
        var hasher = Blake3Hasher()
        hasher.update(bytes)
        return hasher.finalizeBytes(length: length)
    }

    public static func hashHex(_ data: Data, length: Int = outLength) -> String {
        var hasher = Blake3Hasher()
        hasher.update(data)
        return hasher.finalizeHex(length: length)
    }

    public static func hashHex(_ string: String, length: Int = outLength) -> String {
        hashHex(Data(string.utf8), length: length)
    }

    public static func taggedDigest(_ data: Data) -> String {
        "blake3:\(hashHex(data))"
    }

    public static func taggedDigest(_ string: String) -> String {
        "blake3:\(hashHex(string))"
    }

    public static func shortDigest(_ data: Data, prefixBytes: Int = 16) -> String {
        let clamped = max(4, min(outLength, prefixBytes))
        return "blake3:\(hashHex(data, length: outLength).prefix(clamped * 2))"
    }

    // MARK: - Core Compression & Mixing

    @inline(__always)
    private static func rotr32(_ value: UInt32, _ shift: UInt32) -> UInt32 {
        (value >> shift) | (value << (32 - shift))
    }

    @inline(__always)
    private static func g(
        _ state: inout [UInt32],
        _ a: Int,
        _ b: Int,
        _ c: Int,
        _ d: Int,
        _ mx: UInt32,
        _ my: UInt32
    ) {
        state[a] = state[a] &+ state[b] &+ mx
        state[d] = rotr32(state[d] ^ state[a], 16)
        state[c] = state[c] &+ state[d]
        state[b] = rotr32(state[b] ^ state[c], 12)
        state[a] = state[a] &+ state[b] &+ my
        state[d] = rotr32(state[d] ^ state[a], 8)
        state[c] = state[c] &+ state[d]
        state[b] = rotr32(state[b] ^ state[c], 7)
    }

    private static func round(_ state: inout [UInt32], _ m: [UInt32]) {
        // Columns
        g(&state, 0, 4, 8, 12, m[0], m[1])
        g(&state, 1, 5, 9, 13, m[2], m[3])
        g(&state, 2, 6, 10, 14, m[4], m[5])
        g(&state, 3, 7, 11, 15, m[6], m[7])
        // Diagonals
        g(&state, 0, 5, 10, 15, m[8], m[9])
        g(&state, 1, 6, 11, 12, m[10], m[11])
        g(&state, 2, 7, 8, 13, m[12], m[13])
        g(&state, 3, 4, 9, 14, m[14], m[15])
    }

    private static func permute(_ m: [UInt32]) -> [UInt32] {
        var permuted = [UInt32](repeating: 0, count: 16)
        for i in 0..<16 {
            permuted[i] = m[msgPermutation[i]]
        }
        return permuted
    }

    private static func compress(
        chainingValue: [UInt32],
        blockWords: [UInt32],
        counter: UInt64,
        blockLen: UInt32,
        flags: UInt32
    ) -> [UInt32] {
        var state: [UInt32] = [
            chainingValue[0], chainingValue[1], chainingValue[2], chainingValue[3],
            chainingValue[4], chainingValue[5], chainingValue[6], chainingValue[7],
            iv[0], iv[1], iv[2], iv[3],
            UInt32(truncatingIfNeeded: counter),
            UInt32(truncatingIfNeeded: counter >> 32),
            blockLen,
            flags,
        ]
        var block = blockWords
        round(&state, block); block = permute(block) // 1
        round(&state, block); block = permute(block) // 2
        round(&state, block); block = permute(block) // 3
        round(&state, block); block = permute(block) // 4
        round(&state, block); block = permute(block) // 5
        round(&state, block); block = permute(block) // 6
        round(&state, block)                         // 7

        for i in 0..<8 {
            state[i] ^= state[i + 8]
            state[i + 8] ^= chainingValue[i]
        }
        return state
    }

    private static func first8Words(_ words: [UInt32]) -> [UInt32] {
        Array(words.prefix(8))
    }

    private static func parentOutput(
        left: [UInt32],
        right: [UInt32],
        keyWords: [UInt32],
        flags: UInt32
    ) -> Output {
        var blockWords = [UInt32]()
        blockWords.reserveCapacity(16)
        blockWords.append(contentsOf: left.prefix(8))
        blockWords.append(contentsOf: right.prefix(8))
        return Output(
            inputChainingValue: keyWords,
            blockWords: blockWords,
            counter: 0,
            blockLen: UInt32(blockLength),
            flags: flagParent | flags
        )
    }

    private static func parentCV(
        left: [UInt32],
        right: [UInt32],
        keyWords: [UInt32],
        flags: UInt32
    ) -> [UInt32] {
        parentOutput(left: left, right: right, keyWords: keyWords, flags: flags).chainingValue()
    }

    private static func wordsFromLittleEndianBytes(_ bytes: [UInt8]) -> [UInt32] {
        let count = (bytes.count + 3) / 4
        var words = [UInt32](repeating: 0, count: count)
        for i in 0..<count {
            let base = i * 4
            var w: UInt32 = 0
            if base < bytes.count { w |= UInt32(bytes[base]) }
            if base + 1 < bytes.count { w |= UInt32(bytes[base + 1]) << 8 }
            if base + 2 < bytes.count { w |= UInt32(bytes[base + 2]) << 16 }
            if base + 3 < bytes.count { w |= UInt32(bytes[base + 3]) << 24 }
            words[i] = w
        }
        return words
    }
}
