import Foundation
import Testing
@testable import CaptyloMobile

struct WAVEncoderTests {
    @Test func writesA16BitMonoHeaderAndClampedSamples() {
        let data = WAVEncoder.data(samples: [0, 1, -1, 2, .nan], sampleRate: 16_000)
        #expect(data.count == 44 + 10)
        #expect(String(decoding: data[0..<4], as: UTF8.self) == "RIFF")
        #expect(String(decoding: data[8..<12], as: UTF8.self) == "WAVE")
        #expect(readUInt32(data, at: 24) == 16_000)
        #expect(readUInt32(data, at: 40) == 10)
        #expect(readInt16(data, at: 44) == 0)
        #expect(readInt16(data, at: 46) == Int16.max)
        #expect(readInt16(data, at: 48) == -Int16.max)
        #expect(readInt16(data, at: 50) == Int16.max)
        #expect(readInt16(data, at: 52) == 0)
    }

    private func readUInt32(_ data: Data, at offset: Int) -> UInt32 {
        data[offset..<offset + 4].enumerated().reduce(0) { $0 | UInt32($1.element) << (8 * UInt32($1.offset)) }
    }

    private func readInt16(_ data: Data, at offset: Int) -> Int16 {
        Int16(bitPattern: UInt16(data[offset]) | UInt16(data[offset + 1]) << 8)
    }
}
