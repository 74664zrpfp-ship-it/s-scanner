import SwiftUI
import SceneKit

struct StartView: View {
    @State private var latest: URL?

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Spacer()
                Image(systemName: "cube.transparent").font(.system(size: 72)).foregroundStyle(.orange)
                Text("STARK SCAN").font(.system(size: 42, weight: .bold, design: .rounded)).tracking(4)
                Text("created by MH").foregroundStyle(.secondary)
                Text("Version 4").font(.footnote).foregroundStyle(.secondary)
                Spacer()
                NavigationLink("Scannen") { ContentView() }
                    .buttonStyle(.borderedProminent)
                if let latest {
                    NavigationLink("Letzten Scan ansehen") { ViewerView(url: latest) }
                        .buttonStyle(.bordered)
                }
            }
            .controlSize(.large)
            .padding(32)
            .onAppear { latest = Self.newestScan() }
        }
        .tint(.orange)
    }

    static func newestScan() -> URL? {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let files = (try? FileManager.default.contentsOfDirectory(at: docs, includingPropertiesForKeys: nil)) ?? []
        // Namen enthalten den Zeitstempel, der letzte ist der neueste
        return files.filter { $0.pathExtension == "obj" }
            .max { $0.lastPathComponent < $1.lastPathComponent }
    }
}

struct ViewerView: View {
    let url: URL
    @State private var scene = SCNScene()
    @State private var camera = SCNNode()
    @State private var target = SCNVector3Zero
    @State private var info = "Lade Modell …"
    @State private var loaded = false
    @State private var holder = SCNNode()
    @State private var percent = 100.0

    var body: some View {
        VStack(spacing: 8) {
            if loaded { SceneBox(scene: scene, camera: camera, target: target) }
            else { Spacer() }
            Text(info).font(.footnote.monospacedDigit()).multilineTextAlignment(.center)
            HStack {
                Slider(value: $percent, in: 10...200, step: 5)
                Text("\(Int(percent)) %").font(.footnote.monospacedDigit()).frame(width: 52, alignment: .trailing)
            }
            .padding(.horizontal)
            .onChange(of: percent) { _, value in
                let s = Float(value / 100)
                holder.scale = SCNVector3(s, s, s)
            }
            ShareLink("OBJ teilen", item: url)
        }
        .padding(.bottom)
        .navigationTitle("3D-Ansicht")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        // USDZ hat Farben und wird bevorzugt
        let usdz = url.deletingPathExtension().appendingPathExtension("usdz")
        let file = FileManager.default.fileExists(atPath: usdz.path) ? usdz : url
        guard let source = try? SCNScene(url: file) else {
            info = "Datei konnte nicht geladen werden."
            return
        }
        let model = SCNNode()
        source.rootNode.childNodes.forEach { model.addChildNode($0) }
        let (lo, hi) = model.flattenedClone().boundingBox
        let w = hi.x - lo.x, h = hi.y - lo.y, d = hi.z - lo.z
        // mittig auf den Boden stellen
        model.position = SCNVector3(-(lo.x + hi.x) / 2, -lo.y, -(lo.z + hi.z) / 2)
        holder.addChildNode(model)
        scene.rootNode.addChildNode(holder)
        scene.background.contents = UIColor(white: 0.09, alpha: 1)

        let big = max(w, h, d, 0.05)
        let step: Float = big > 0.5 ? 0.1 : 0.02
        let half = step * 10
        for i in -10...10 {
            let p = Float(i) * step
            line(SCNVector3(p, 0, -half), SCNVector3(p, 0, half), .darkGray)
            line(SCNVector3(-half, 0, p), SCNVector3(half, 0, p), .darkGray)
        }
        line(SCNVector3Zero, SCNVector3(big, 0, 0), .systemRed)
        line(SCNVector3Zero, SCNVector3(0, 0, big), .systemGreen)
        line(SCNVector3Zero, SCNVector3(0, big, 0), .systemBlue)

        camera.camera = SCNCamera()
        camera.camera?.zNear = 0.001
        target = SCNVector3(0, h / 2, 0)
        camera.position = SCNVector3(big * 1.6, big * 1.4, big * 2.2)
        camera.look(at: target)
        scene.rootNode.addChildNode(camera)

        info = String(format: "Breite X %.1f mm · Tiefe Y %.1f mm · Höhe Z %.1f mm\nRaster %.0f cm",
                      w * 1000, d * 1000, h * 1000, step * 100)
        loaded = true
    }

    private func line(_ a: SCNVector3, _ b: SCNVector3, _ color: UIColor) {
        let geometry = SCNGeometry(
            sources: [SCNGeometrySource(vertices: [a, b])],
            elements: [SCNGeometryElement(indices: [UInt16(0), UInt16(1)], primitiveType: .line)])
        geometry.firstMaterial?.diffuse.contents = color
        geometry.firstMaterial?.lightingModel = .constant
        scene.rootNode.addChildNode(SCNNode(geometry: geometry))
    }
}

struct SceneBox: UIViewRepresentable {
    let scene: SCNScene
    let camera: SCNNode
    let target: SCNVector3

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = scene
        view.pointOfView = camera
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        view.defaultCameraController.target = target
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {}
}
