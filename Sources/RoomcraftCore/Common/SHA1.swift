import Foundation

/// Pure-Swift SHA-1 (FIPS 180-4) used for Sweet Home 3D ContentDigests.
internal func sha1(_ data: Data) -> [UInt8] {
    var h0: UInt32 = 0x67452301
    var h1: UInt32 = 0xEFCDAB89
    var h2: UInt32 = 0x98BADCFE
    var h3: UInt32 = 0x10325476
    var h4: UInt32 = 0xC3D2E1F0

    @inline(__always)
    func rotl(_ x: UInt32, _ n: UInt32) -> UInt32 {
        (x << n) | (x >> (32 - n))
    }

    var w = [UInt32](repeating: 0, count: 80)

    @inline(__always)
    func processBlock(_ block: UnsafePointer<UInt8>) {
        for i in 0..<16 {
            let o = i * 4
            w[i] = (UInt32(block[o]) << 24)
                | (UInt32(block[o + 1]) << 16)
                | (UInt32(block[o + 2]) << 8)
                | UInt32(block[o + 3])
        }
        for i in 16..<80 {
            w[i] = rotl(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1)
        }

        var a = h0
        var b = h1
        var c = h2
        var d = h3
        var e = h4

        for i in 0..<80 {
            let f: UInt32
            let k: UInt32
            switch i {
            case 0..<20:
                f = (b & c) | ((~b) & d)
                k = 0x5A827999
            case 20..<40:
                f = b ^ c ^ d
                k = 0x6ED9EBA1
            case 40..<60:
                f = (b & c) | (b & d) | (c & d)
                k = 0x8F1BBCDC
            default:
                f = b ^ c ^ d
                k = 0xCA62C1D6
            }
            let temp = rotl(a, 5) &+ f &+ e &+ k &+ w[i]
            e = d
            d = c
            c = rotl(b, 30)
            b = a
            a = temp
        }

        h0 &+= a
        h1 &+= b
        h2 &+= c
        h3 &+= d
        h4 &+= e
    }

    let totalBytes = data.count
    let fullBlocks = totalBytes / 64
    let remainder = totalBytes % 64

    data.withUnsafeBytes { rawBuffer in
        if let base = rawBuffer.bindMemory(to: UInt8.self).baseAddress {
            for i in 0..<fullBlocks {
                processBlock(base.advanced(by: i * 64))
            }
        }
    }

    var tail = [UInt8](repeating: 0, count: remainder + 1 + 8 + 64)
    if remainder > 0 {
        let start = data.index(data.startIndex, offsetBy: fullBlocks * 64)
        data.copyBytes(to: &tail, from: start..<data.endIndex)
    }
    tail[remainder] = 0x80
    let zeroPadStart = remainder + 1
    let paddedLen: Int
    if remainder < 56 {
        paddedLen = 64
    } else {
        paddedLen = 128
    }
    for i in zeroPadStart..<(paddedLen - 8) {
        tail[i] = 0
    }
    let bitLen = UInt64(totalBytes) &* 8
    for i in 0..<8 {
        tail[paddedLen - 8 + i] = UInt8((bitLen >> ((7 - i) * 8)) & 0xFF)
    }

    tail.withUnsafeBufferPointer { buf in
        if let base = buf.baseAddress {
            processBlock(base)
            if paddedLen == 128 {
                processBlock(base.advanced(by: 64))
            }
        }
    }

    var digest = [UInt8](repeating: 0, count: 20)
    for (idx, word) in [h0, h1, h2, h3, h4].enumerated() {
        let o = idx * 4
        digest[o]     = UInt8((word >> 24) & 0xFF)
        digest[o + 1] = UInt8((word >> 16) & 0xFF)
        digest[o + 2] = UInt8((word >> 8) & 0xFF)
        digest[o + 3] = UInt8(word & 0xFF)
    }
    return digest
}
