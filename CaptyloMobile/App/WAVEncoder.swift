import Foundation

/// 16-bit PCM mono WAV from Float samples in -1...1 (the cloud's dictation format).
enum WAVEncoder {
    static func data(samples: [Float], sampleRate: Int) -> Data {
        let byteCount = samples.count * 2
        var data = Data(capacity: 44 + byteCount)
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + byteCount), to: &data)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        append(UInt32(16), to: &data)
        append(UInt16(1), to: &data) // PCM
        append(UInt16(1), to: &data) // mono
        append(UInt32(sampleRate), to: &data)
        append(UInt32(sampleRate * 2), to: &data) // byte rate
        append(UInt16(2), to: &data) // block align
        append(UInt16(16), to: &data) // bits per sample
        data.append(contentsOf: Array("data".utf8))
        append(UInt32(byteCount), to: &data)
        for sample in samples {
            let clamped = max(-1, min(1, sample.isFinite ? sample : 0))
            append(UInt16(bitPattern: Int16((clamped * Float(Int16.max)).rounded())), to: &data)
        }
        return data
    }

    private static func append(_ value: UInt32, to data: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }

    private static func append(_ value: UInt16, to data: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
}
