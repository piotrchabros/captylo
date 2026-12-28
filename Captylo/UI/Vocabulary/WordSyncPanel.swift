import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

/// "Wspólne słowa": one "Bogactwo słów" for the Mac and the iPhone, through the user's own server.
@MainActor
struct WordSyncPanel: View {
    let sync: WordSync
    let isHistorySaved: Bool
    @State private var address = ""
    @State private var accessCode = ""
    @State private var link: SyncLink?
    @State private var confirmsDisconnect = false

    var body: some View {
        GlassPanel(spacing: 14) {
            GlassSectionHeader("Wspólne słowa", systemImage: "arrow.triangle.2.circlepath") {
                if sync.isConnected {
                    Button("Synchronizuj teraz") { Task { await sync.sync() } }
                        .buttonStyle(.glass(.neutral, size: .small, shape: .capsule))
                        .disabled(sync.isSyncing || !isHistorySaved)
                }
            }
            if let server = sync.server {
                connected(server)
            } else {
                form
            }
            if let error = sync.error {
                Text(verbatim: error)
                    .font(GlassFont.caption)
                    .foregroundStyle(GlassColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if sync.isConnected, !isHistorySaved {
                caption("Synchronizacja czeka, bo zapisywanie historii jest wyłączone.")
            }
            caption("Co 15 minut Captylo wysyła na Twój serwer wszystko, co podyktujesz, i Twoje wypowiedzi z połączonych rozmów. Teksty szyfruje na urządzeniu, a klucz mają tylko Twoje urządzenia. Dyktowania z iPhone'a trafiają też do Historii.")
        }
    }

    @ViewBuilder
    private func connected(_ server: URL) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: server.host() ?? "")
                    .font(GlassFont.bodyMedium)
                    .foregroundStyle(GlassColor.textPrimary)
                if let date = sync.syncedAt {
                    caption("Ostatnia synchronizacja: \(date.formatted(.dateTime.day().month().hour().minute().locale(AppLocale.current)))")
                }
            }
            Spacer(minLength: 8)
            if sync.isSyncing {
                ProgressView().controlSize(.small)
            }
            Button(link == nil ? "Połącz iPhone'a" : "Ukryj kod") {
                if link == nil {
                    Task { link = await sync.link() }
                } else {
                    link = nil
                }
            }
            .buttonStyle(.glass(.neutral, size: .small, shape: .capsule))
            Button("Odłącz") { confirmsDisconnect = true }
                .buttonStyle(.plain)
                .font(GlassFont.caption)
                .foregroundStyle(GlassColor.textSecondary)
                .confirmationDialog("Odłączyć ten Mac?", isPresented: $confirmsDisconnect, titleVisibility: .visible) {
                    Button("Odłącz", role: .destructive) {
                        link = nil
                        Task { await sync.disconnect() }
                    }
                } message: {
                    Text("Dane na serwerze i na iPhonie zostaną. Klucz zniknie z tego Maca, a bez niego nie odczytasz danych z serwera. Ma go jeszcze tylko połączony iPhone.")
                }
        }
        if let link {
            HStack(alignment: .top, spacing: 14) {
                if let image = Self.qrCode(link.text) {
                    Image(nsImage: image)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 190, height: 190)
                        .padding(8)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .accessibilityLabel(Text("Kod QR do połączenia iPhone'a"))
                }
                VStack(alignment: .leading, spacing: 10) {
                    caption("Zeskanuj kod aparatem iPhone'a i otwórz go w Captylo.")
                    caption("Kod zawiera klucz do Twoich tekstów. Nie pokazuj go i nie wysyłaj nikomu.")
                    Button("Skopiuj kod") {
                        NSPasteboard.general.clearContents()
                        // Clipboard managers skip what is marked as concealed.
                        NSPasteboard.general.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
                        NSPasteboard.general.setString(link.text, forType: .string)
                    }
                    .buttonStyle(.glass(.neutral, size: .small, shape: .capsule))
                }
            }
        }
    }

    private var form: some View {
        HStack(spacing: 10) {
            TextField("Adres serwera", text: $address)
                .textFieldStyle(.glass)
            GlassSecureField("Kod dostępu", text: $accessCode)
            if sync.isSyncing {
                ProgressView().controlSize(.small)
            }
            Button("Połącz serwer") {
                Task {
                    await sync.connect(address: address, accessCode: accessCode)
                    if sync.isConnected {
                        address = ""
                        accessCode = ""
                    }
                }
            }
            .buttonStyle(.glass(.neutral, size: .small, shape: .capsule))
            .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty || sync.isSyncing || !isHistorySaved)
        }
    }

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(GlassFont.caption)
            .foregroundStyle(GlassColor.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private static func qrCode(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage else { return nil }
        let image = NSImage(size: output.extent.size)
        image.addRepresentation(NSCIImageRep(ciImage: output))
        return image
    }
}
