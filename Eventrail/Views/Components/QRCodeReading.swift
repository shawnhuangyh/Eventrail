import AVFoundation
import PhotosUI
import SwiftUI
#if !targetEnvironment(macCatalyst)
import Vision
import VisionKit
#endif

/// The button a screen reads a QR code from: the camera, live, or a picture
/// in Photos — Photos alone where no camera can read one, on a Mac, an iPad
/// without one and the Simulator.
///
/// It only asks. What is picked or scanned is read by ``SwiftUI/View/readsQRCodes(isPicking:isScanning:isReading:prompt:nothingFound:closed:take:)``
/// on the screen that holds it, over the same two bindings, so a screen with
/// several lists reads them all through one camera and one picker.
///
/// `others` are ways to add the same thing without a code, under the two.
struct QRCodeMenu<Label: View, Others: View>: View {
    @Environment(\.openURL) private var openURL

    @Binding var isPicking: Bool
    @Binding var isScanning: Bool
    /// Whether a picture is being read, which nothing else can be meanwhile.
    let isReading: Bool
    /// Called before either is opened, where the screen has to know which of
    /// its buttons asked.
    var asking: () -> Void = {}
    @ViewBuilder let label: Label
    @ViewBuilder let others: Others

    @State private var isCameraRefused = false

    private var canScan: Bool {
        #if targetEnvironment(macCatalyst)
        false
        #else
        DataScannerViewController.isSupported
        #endif
    }

    var body: some View {
        Group {
            if canScan || Others.self != EmptyView.self {
                Menu {
                    if canScan {
                        Button("Scan QR Code", systemImage: "qrcode.viewfinder", action: openCamera)
                    }
                    Button("Choose from Photos", systemImage: "photo.on.rectangle", action: openPhotos)
                    others
                } label: {
                    label
                }
                .menuOrder(.fixed)
            } else {
                Button(action: openPhotos) { label }
            }
        }
        .buttonStyle(.plain)
        .disabled(isReading)
        .alert("Couldn't Open the Camera", isPresented: $isCameraRefused) {
            Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Eventrail isn't allowed to use the camera. You can allow it in Settings.")
        }
    }

    private func openPhotos() {
        asking()
        isPicking = true
    }

    /// The camera, once it is allowed: asked for the first time here, and
    /// pointed at Settings where it was refused.
    private func openCamera() {
        asking()
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            isScanning = true
        case .notDetermined:
            Task {
                if await AVCaptureDevice.requestAccess(for: .video) { isScanning = true }
            }
        default:
            isCameraRefused = true
        }
    }
}

extension QRCodeMenu where Others == EmptyView {
    init(isPicking: Binding<Bool>, isScanning: Binding<Bool>, isReading: Bool,
         asking: @escaping () -> Void = {}, @ViewBuilder label: () -> Label) {
        self.init(isPicking: isPicking, isScanning: isScanning, isReading: isReading, asking: asking,
                  label: label, others: EmptyView.init)
    }
}

extension View {
    /// The camera and the picker a ``QRCodeMenu`` opens, and the links read
    /// through either handed to `take` — never none: that is said here, with
    /// `nothingFound` under it. The picture goes as soon as it is read
    /// (``QRCodeReader``).
    ///
    /// `closed` is called once either has gone, for a page that may not be
    /// moved while one is up (``EventSheetsHold``).
    func readsQRCodes(isPicking: Binding<Bool>, isScanning: Binding<Bool>, isReading: Binding<Bool>,
                      prompt: LocalizedStringKey, nothingFound: LocalizedStringKey,
                      closed: @escaping () -> Void = {}, take: @escaping ([URL]) -> Void) -> some View {
        modifier(QRCodeReads(isPicking: isPicking, isScanning: isScanning, isReading: isReading,
                             prompt: prompt, nothingFound: nothingFound, closed: closed, take: take))
    }
}

private struct QRCodeReads: ViewModifier {
    @Binding var isPicking: Bool
    @Binding var isScanning: Bool
    @Binding var isReading: Bool
    let prompt: LocalizedStringKey
    let nothingFound: LocalizedStringKey
    let closed: () -> Void
    let take: ([URL]) -> Void

    @State private var picture: PhotosPickerItem?
    @State private var isFoundNothing = false
    /// What the camera read, until it has gone: asked about while it was still
    /// going, a dialog never came.
    @State private var scanned: URL?

    func body(content: Content) -> some View {
        content
            // Photos' own picker, which runs outside the app: it asks for no
            // permission and hands over the one picture picked.
            .photosPicker(isPresented: $isPicking, selection: $picture, matching: .images,
                          preferredItemEncoding: .current)
            .onChange(of: isPicking) { _, picking in
                if !picking { closed() }
            }
            .onChange(of: picture) { _, picture in
                guard let picture else { return }
                self.picture = nil
                read(picture)
            }
            #if !targetEnvironment(macCatalyst)
            .fullScreenCover(isPresented: $isScanning) {
                closed()
                if let scanned {
                    self.scanned = nil
                    take([scanned])
                }
            } content: {
                QRCodeCamera(prompt: prompt) { link in
                    scanned = link
                    isScanning = false
                }
            }
            #endif
            .alert("No Link Found", isPresented: $isFoundNothing) {
                Button("OK") {}
            } message: {
                Text(nothingFound)
            }
    }

    /// Reads the picture picked in Photos, which goes as soon as it is read.
    private func read(_ picture: PhotosPickerItem) {
        isReading = true
        Task {
            defer { isReading = false }
            let data = try? await picture.loadTransferable(type: Data.self)
            let links = if let data { (try? await QRCodeReader.links(in: data)) ?? [] } else { [URL]() }
            if links.isEmpty { isFoundNothing = true } else { take(links) }
        }
    }
}

#if !targetEnvironment(macCatalyst)
/// The camera, reading QR codes as it looks: pointed at a code in a crowd,
/// nothing has to be held still for a shutter, and a blurred frame only means
/// the next one is read. The first code holding a web page is handed over; any
/// other is passed by.
private struct QRCodeCamera: View {
    @Environment(\.dismiss) private var dismiss
    /// Moved once the cover has come up, which asks the scanner again: asked
    /// while it was still on its way, it may not start.
    @State private var isUp = false
    let prompt: LocalizedStringKey
    let found: (URL) -> Void

    var body: some View {
        QRCodeScanner(isUp: isUp, found: found)
            .ignoresSafeArea()
            .task {
                try? await Task.sleep(for: .milliseconds(500))
                isUp = true
            }
            .overlay(alignment: .topTrailing) {
                CloseButton { dismiss() }
                    .padding(16)
            }
            .overlay(alignment: .bottom) {
                Text(prompt)
                    .scalingFont(size: 14, weight: .medium)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassCapsule()
                    .padding(24)
            }
    }
}

private struct QRCodeScanner: UIViewControllerRepresentable {
    let isUp: Bool
    let found: (URL) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr, .microQR])],
                                                qualityLevel: .accurate,
                                                isHighFrameRateTrackingEnabled: false,
                                                isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if !scanner.isScanning { try? scanner.startScanning() }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(found: found) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private let found: (URL) -> Void
        private var isDone = false

        init(found: @escaping (URL) -> Void) { self.found = found }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            guard !isDone else { return }
            for case .barcode(let code) in items {
                guard let text = code.payloadStringValue, let link = QRCodeLink.link(inCode: text) else { continue }
                isDone = true
                found(link)
                return
            }
        }
    }
}
#endif
