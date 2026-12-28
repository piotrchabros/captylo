import CryptoKit
import Foundation

/// Encrypts records on the device. The server gets an id it cannot read (an HMAC) and a sealed
/// blob; the id is authenticated with the blob, so records cannot be swapped.
struct SyncCipher {
    private let sealing: SymmetricKey
    private let naming: SymmetricKey

    init(key: Data) {
        let master = SymmetricKey(data: key)
        sealing = HKDF<SHA256>.deriveKey(inputKeyMaterial: master, info: Data("captylo.sync.v1.seal".utf8), outputByteCount: 32)
        naming = HKDF<SHA256>.deriveKey(inputKeyMaterial: master, info: Data("captylo.sync.v1.name".utf8), outputByteCount: 32)
    }

    func seal(_ record: SyncRecord) throws -> SyncItem {
        let id = name(record.key)
        let sealed = try ChaChaPoly.seal(try JSONEncoder().encode(record), using: sealing, authenticating: Data(id.utf8))
        return SyncItem(id: id, data: sealed.combined)
    }

    func open(_ item: SyncItem) throws -> SyncRecord {
        guard let box = try? ChaChaPoly.SealedBox(combined: item.data),
              let data = try? ChaChaPoly.open(box, using: sealing, authenticating: Data(item.id.utf8)) else { throw SyncError.wrongKey }
        return try JSONDecoder().decode(SyncRecord.self, from: data)
    }

    private func name(_ key: String) -> String {
        HMAC<SHA256>.authenticationCode(for: Data(key.utf8), using: naming).map { String(format: "%02x", $0) }.joined()
    }
}
