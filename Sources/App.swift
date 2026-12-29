import SwiftUI
import RealityKit
import ModelIO

@main
struct StarkScanApp: App {
        var body: some SwiftUI.Scene { WindowGroup { StartView().preferredColorScheme(.dark) } } 
}

@MainActor
struct ContentView: View {
    @State private var session: ObjectCaptureSession?
    @State private var message = "Objekt frei hinstellen, dann Neuer Scan."
    @State private var progress: Double?
    @State private var result: URL?
    @State private var pass = 1
    @State private var flipping = false

    var body: some View {
        ZStack {
            if let session {
                ObjectCaptureView(session: session).ignoresSafeArea()
            }
            VStack(spacing: 12) {
                Text("ORBIT SCAN").font(.headline)
                Text(message).font(.footnote).multilineTextAlignment(.center)
                Spacer()
                if let progress { ProgressView(value: progress) }
                controls
            }.padding()
        }
        .buttonStyle(.borderedProminent).tint(.orange)
    }

    @ViewBuilder private var controls: some View {
        if let session {
            switch session.state {
            case .ready:
                Button("Objekt erfassen") {
                    if !session.startDetecting() { message = "Kein Objekt erkannt. Kreuz auf das Objekt richten." }
                }
            case .detecting:
                Button("Aufnahme starten") {
                    message = "Langsam einmal herum, dann höher und noch einmal."
                    session.startCapturing()
                }
            case .capturing where flipping:
                Button("Umgelegt, weiter") {
                    // Umlegen nur bei pausierter Aufnahme aufrufen, danach fortsetzen
                    flipping = false
                    pass += 1
                    message = "Kreuz wieder auf das Objekt richten."
                    session.beginNewScanPassAfterFlip()
                    session.resume()
                }
            case .capturing:
                Text("Durchgang \(pass) · \(session.numberOfShotsTaken) Fotos")
                if session.userCompletedScanPass {
                    Text("Runde komplett. Jetzt umlegen, neue Runde oder Fertig.")
                        .font(.footnote).multilineTextAlignment(.center)
                }
                Button("Objekt umlegen") {
                    session.pause()
                    flipping = true
                    message = "Objekt auf eine andere Seite legen, dann weiter."
                }
                Button("Neue Runde ohne Umlegen") {
                    pass += 1
                    message = "Noch eine Runde, diesmal höher oder tiefer."
                    session.beginNewScanPass()
                }
                Button("Fertig") { session.finish() }.disabled(session.numberOfShotsTaken < 20)
            default:
                ProgressView()
            }
            Button("Abbrechen") { session.cancel(); self.session = nil }
        } else if progress == nil {
            if let result { NavigationLink("In 3D ansehen") { ViewerView(url: result) } }
            Button("Neuer Scan") { start() }
        }
    }

    private func start() {
        guard ObjectCaptureSession.isSupported, PhotogrammetrySession.isSupported else {
            message = "Object Capture wird auf diesem Gerät nicht unterstützt."
            return
        }
        let id = Int(Date().timeIntervalSince1970)
        let images = FileManager.default.temporaryDirectory.appendingPathComponent("bilder-\(id)")
        do {
            try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        } catch {
            message = error.localizedDescription
            return
        }
        let capture = ObjectCaptureSession()
        capture.start(imagesDirectory: images)
        session = capture
        pass = 1
        flipping = false
        result = nil
        message = "Kreuz auf das Objekt richten."
        Task {
            for await state in capture.stateUpdates {
                if case .completed = state {
                    session = nil
                    await build(images: images, id: id)
                    break
                }
                if case .failed(let error) = state {
                    session = nil
                    message = "Fehler: \(error.localizedDescription)"
                    break
                }
            }
        }
    }

    private func build(images: URL, id: Int) async {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let usdz = docs.appendingPathComponent("scan-\(id).usdz")
        let obj = docs.appendingPathComponent("scan-\(id).obj")
        progress = 0
        message = "3D-Modell wird berechnet. App offen lassen."
        UIApplication.shared.isIdleTimerDisabled = true
        defer {
            progress = nil
            UIApplication.shared.isIdleTimerDisabled = false
        }
        do {
            let photo = try PhotogrammetrySession(input: images)
            try photo.process(requests: [.modelFile(url: usdz)])
            for try await output in photo.outputs {
                if case .requestProgress(_, let fraction) = output { progress = fraction }
                if case .requestError(_, let error) = output { throw error }
                if case .processingComplete = output { break }
            }
            try MDLAsset(url: usdz).export(to: obj)
            result = obj
            message = "Gespeichert: scan-\(id).obj"
            try? FileManager.default.removeItem(at: images)
        } catch {
            message = "Fehler: \(error.localizedDescription)"
        }
    }
}
