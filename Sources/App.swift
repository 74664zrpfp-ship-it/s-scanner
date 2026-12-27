import SwiftUI
import RealityKit
import ARKit
import Combine

@main
struct StarkScanApp: App {
    var body: some SwiftUI.Scene { WindowGroup { ContentView().preferredColorScheme(.dark) } }
}

@MainActor final class Scanner: ObservableObject {
    let view = ARView(frame: .zero)
    @Published var running = false
    @Published var started = false
    @Published var triangles = 0
    @Published var message = "Start tippen und das Objekt langsam umrunden."
    let supported = ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh)

    private var meshes: [ARMeshAnchor] {
        view.session.currentFrame?.anchors.compactMap { $0 as? ARMeshAnchor } ?? []
    }

    func start() {
        guard supported else { message = "Dieses Gerät hat keinen LiDAR-Sensor."; return }
        let config = ARWorldTrackingConfiguration()
        config.sceneReconstruction = .mesh
        view.debugOptions.insert(.showSceneUnderstanding)
        view.session.run(config, options: started ? [] : [.resetTracking, .removeExistingAnchors, .resetSceneReconstruction])
        started = true
        running = true
        message = "Scan läuft"
    }

    func pause() {
        view.session.pause()
        running = false
        message = "Pausiert"
    }

    func update() { if running { triangles = meshes.reduce(0) { $0 + $1.geometry.faces.count } } }

    // radius in Metern um den Punkt in der Bildmitte, nil = alles
    func finish(radius: Float?) {
        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        let hit = view.raycast(from: center, allowing: .estimatedPlane, alignment: .any).first
        if radius != nil && hit == nil { message = "Ziele auf das Objekt und tippe erneut."; return }
        let target = hit.map { SIMD3<Float>($0.worldTransform.columns.3.x, $0.worldTransform.columns.3.y, $0.worldTransform.columns.3.z) }

        var obj = ""
        var next = 1
        for anchor in meshes {
            let g = anchor.geometry
            let v = g.vertices
            var points: [SIMD3<Float>] = []
            for i in 0..<v.count {
                let p = v.buffer.contents().advanced(by: v.offset + v.stride * i).assumingMemoryBound(to: Float.self)
                let w = anchor.transform * SIMD4<Float>(p[0], p[1], p[2], 1)
                points.append(SIMD3(w.x, w.y, w.z))
            }
            let f = g.faces
            for face in 0..<f.count {
                let ids = (0..<3).map { k -> Int in
                    let at = f.buffer.contents().advanced(by: (face * 3 + k) * f.bytesPerIndex)
                    return Int(at.assumingMemoryBound(to: UInt32.self).pointee)
                }
                if let r = radius, let t = target,
                   ids.contains(where: { simd_distance(points[$0], t) > r }) { continue }
                for i in ids { obj += "v \(points[i].x) \(points[i].y) \(points[i].z)\n" }
                obj += "f \(next) \(next + 1) \(next + 2)\n"
                next += 3
            }
        }
        if next == 1 { message = "Keine Geometrie erfasst."; return }

        let name = "scan-\(Int(Date().timeIntervalSince1970)).obj"
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(name)
        do {
            try obj.write(to: url, atomically: true, encoding: .utf8)
            pause()
            started = false
            message = "Gespeichert: \(name)"
        } catch {
            message = "Speichern fehlgeschlagen: \(error.localizedDescription)"
        }
    }
}

struct CameraView: UIViewRepresentable {
    let view: ARView
    func makeUIView(context: Context) -> ARView { view }
    func updateUIView(_ uiView: ARView, context: Context) {}
}

struct ContentView: View {
    @StateObject private var scanner = Scanner()
    @State private var radius: Float = 0.3
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            CameraView(view: scanner.view).ignoresSafeArea()
            Image(systemName: "plus").foregroundStyle(.orange)
                .ignoresSafeArea()
            VStack(spacing: 12) {
                Text("STARK SCAN").font(.headline)
                Text("\(scanner.message) · \(scanner.triangles) Dreiecke").font(.footnote)
                Spacer()
                Picker("Ausschnitt", selection: $radius) {
                    Text("15 cm").tag(Float(0.15))
                    Text("30 cm").tag(Float(0.3))
                    Text("1 m").tag(Float(1))
                    Text("Alles").tag(Float(0))
                }.pickerStyle(.segmented)
                HStack {
                    Button(scanner.running ? "Pause" : (scanner.started ? "Weiter" : "Start")) {
                        scanner.running ? scanner.pause() : scanner.start()
                    }
                    Button("Fertig") { scanner.finish(radius: radius == 0 ? nil : radius) }
                        .disabled(!scanner.running)
                }.buttonStyle(.borderedProminent).tint(.orange)
            }.padding()
        }
        .onReceive(timer) { _ in scanner.update() }
    }
}
