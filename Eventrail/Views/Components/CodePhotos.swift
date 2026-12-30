import AVFoundation
import PhotosUI
import SwiftUI
import VisionKit

/// Serial codes on their way in: the picker or the camera up, and what came
/// of either, or of the clipboard, for Add Codes to read (``AddCodesView``).
struct CodeIntake {
    var isPicking = false
    var isShooting = false
    var source: CodeSource?

    /// Takes what is on the clipboard — or nothing, which Add Codes says it
    /// found no codes in.
    mutating func paste() {
        source = CodeSource(.text(UIPasteboard.general.string ?? ""))
    }
}

/// What codes are read out of.
struct CodeSource: Identifiable {
    enum Kind {
        case photos([PhotosPickerItem])
        /// The pages the document camera took.
        case pages([Data])
        case text(String)
    }

    let id = UUID()
    let kind: Kind

    init(_ kind: Kind) { self.kind = kind }
}

/// The button codes are read off photos from: the document camera, which
/// takes one slip after another, or Photos — Photos alone where there is no
/// camera to scan with, a Mac, an iPad without one and the Simulator.
///
/// It only asks, as ``QRCodeMenu`` does: what is picked or taken is handed on
/// by ``SwiftUI/View/takesCodePhotos(_:)`` on the screen that holds it, over
/// the same binding. `others` are ways to add codes without a photo.
struct CodePhotosMenu<Label: View, Others: View>: View {
    @Environment(\.openURL) private var openURL

    @Binding var intake: CodeIntake
    @ViewBuilder let label: Label
    @ViewBuilder let others: Others

    @State private var isCameraRefused = false

    private var canShoot: Bool { VNDocumentCameraViewController.isSupported }

    var body: some View {
        Group {
            if canShoot || Others.self != EmptyView.self {
                Menu {
                    if canShoot {
                        Button("Scan with Camera", systemImage: "doc.viewfinder", action: openCamera)
                    }
                    Button("Choose from Photos", systemImage: "photo.on.rectangle") { intake.isPicking = true }
                    others
                } label: {
                    label
                }
                .menuOrder(.fixed)
            } else {
                Button { intake.isPicking = true } label: { label }
            }
        }
        .buttonStyle(.plain)
        .alert("Couldn't Open the Camera", isPresented: $isCameraRefused) {
            Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Eventrail isn't allowed to use the camera. You can allow it in Settings.")
        }
    }

    /// The camera, once it is allowed: asked for the first time here, and
    /// pointed at Settings where it was refused.
    private func openCamera() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            intake.isShooting = true
        case .notDetermined:
            Task {
                if await AVCaptureDevice.requestAccess(for: .video) { intake.isShooting = true }
            }
        default:
            isCameraRefused = true
        }
    }
}

extension CodePhotosMenu where Others == EmptyView {
    init(intake: Binding<CodeIntake>, @ViewBuilder label: () -> Label) {
        self.init(intake: intake, label: label, others: EmptyView.init)
    }
}

extension View {
    /// The picker and the camera a ``CodePhotosMenu`` opens, and what came of
    /// either left on `intake` once it has gone.
    func takesCodePhotos(_ intake: Binding<CodeIntake>) -> some View {
        modifier(CodePhotos(intake: intake))
    }

    /// Adds serial codes to `entry`, a round written on `event`: the picker,
    /// the camera, and Add Codes over whatever they or the clipboard gave.
    /// The change that puts the codes on the round is handed to `take`, and
    /// `closed` called once Add Codes has gone, whether or not any were added.
    func addsCodes(_ intake: Binding<CodeIntake>, to entry: LotteryEntry, of event: Event,
                   take: @escaping ((inout LotteryEntry) -> Void) -> Void, closed: @escaping () -> Void = {}) -> some View {
        takesCodePhotos(intake)
            .sheet(item: intake.source, onDismiss: closed) { source in
                AddCodesView(source: source, to: entry, of: event, add: take)
                    .macSheetSize(.form)
            }
    }
}

private struct CodePhotos: ViewModifier {
    @Binding var intake: CodeIntake

    @State private var photos: [PhotosPickerItem] = []
    /// What the camera took, until it has gone: a sheet asked for while it
    /// was still going would not come.
    @State private var pages: [Data] = []

    /// More slips than anybody photographs one by one, and few enough to hold
    /// at once.
    private static let mostPhotos = 30

    func body(content: Content) -> some View {
        content
            // Photos' own picker, which runs outside the app: it asks for no
            // permission and hands over the pictures picked, in that order.
            .photosPicker(isPresented: $intake.isPicking, selection: $photos, maxSelectionCount: Self.mostPhotos,
                          selectionBehavior: .ordered, matching: .images, preferredItemEncoding: .current)
            .onChange(of: photos) { _, picked in
                guard !picked.isEmpty else { return }
                photos = []
                intake.source = CodeSource(.photos(picked))
            }
            .fullScreenCover(isPresented: $intake.isShooting) {
                guard !pages.isEmpty else { return }
                intake.source = CodeSource(.pages(pages))
                pages = []
            } content: {
                DocumentCamera { taken in
                    pages = taken
                    intake.isShooting = false
                }
                .ignoresSafeArea()
            }
    }
}
