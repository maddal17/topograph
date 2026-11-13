import Compression
import Foundation

public enum PlantUMLTranscoder {
    private static let alphabet = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-_".utf8)

    public struct EncodedPayload: Sendable, Equatable {
        public let encoded: String
        public let leadingTrimmedLines: Int
        public let normalizedSource: String
    }

    /// Trims only leading blank/comment lines prior to the first `@start...` directive so
    /// PlantUML's `ArobaseStringCompressor` does not wrap non-UML diagrams (e.g. `@startmindmap`)
    /// in an extra `@startuml` block, while preserving an exact line offset for error reporting.
    public static func prepareAndEncode(_ source: String) -> EncodedPayload {
        let normalizedNewlines = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let lines = normalizedNewlines.components(separatedBy: "\n")
        var firstStartIndex: Int?
        for (idx, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("@start") {
                firstStartIndex = idx
                break
            }
            if !trimmed.isEmpty && !trimmed.hasPrefix("'") {
                break
            }
        }

        let trimmedCount: Int
        let payloadSource: String
        if let startIdx = firstStartIndex, startIdx > 0 {
            trimmedCount = startIdx
            payloadSource = lines[startIdx...].joined(separator: "\n")
        } else {
            trimmedCount = 0
            payloadSource = normalizedNewlines
        }

        let encoded = encodeRawDeflate(payloadSource)
        return EncodedPayload(
            encoded: encoded,
            leadingTrimmedLines: trimmedCount,
            normalizedSource: payloadSource
        )
    }

    public static func encodeRawDeflate(_ text: String) -> String {
        let utf8 = Array(text.utf8)
        guard !utf8.isEmpty else { return "" }

        var capacity = max(8192, utf8.count * 2 + 1024)
        var compressedCount = 0
        var buffer = [UInt8]()

        // Retry with larger buffer if output fills the allocation exactly.
        for _ in 0..<4 {
            buffer = [UInt8](repeating: 0, count: capacity)
            compressedCount = utf8.withUnsafeBufferPointer { srcPtr in
                buffer.withUnsafeMutableBufferPointer { dstPtr in
                    compression_encode_buffer(
                        dstPtr.baseAddress!,
                        capacity,
                        srcPtr.baseAddress!,
                        utf8.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
            }
            if compressedCount > 0 && compressedCount < capacity {
                break
            }
            capacity *= 2
        }

        guard compressedCount > 0 else { return "" }

        var out: [UInt8] = []
        out.reserveCapacity((compressedCount * 4 + 2) / 3 + 4)

        var i = 0
        while i < compressedCount {
            let b1 = Int(buffer[i])
            let b2 = (i + 1 < compressedCount) ? Int(buffer[i + 1]) : 0
            let b3 = (i + 2 < compressedCount) ? Int(buffer[i + 2]) : 0

            let c1 = b1 >> 2
            let c2 = ((b1 & 0x03) << 4) | (b2 >> 4)
            let c3 = ((b2 & 0x0F) << 2) | (b3 >> 6)
            let c4 = b3 & 0x3F

            out.append(alphabet[c1 & 0x3F])
            out.append(alphabet[c2 & 0x3F])
            out.append(alphabet[c3 & 0x3F])
            out.append(alphabet[c4 & 0x3F])
            i += 3
        }

        return String(decoding: out, as: UTF8.self)
    }
}
