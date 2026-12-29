import SwiftUI
import SceneKit

struct StartView: View {
    @State private var latest: URL?
    @State private var showCalibration = false
    @AppStorage("introSeen") private var introSeen = false
    @AppStorage("calibrated") private var calibrated = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Spacer()
                Image(systemName: "cube.transparent").font(.system(size: 72)).foregroundStyle(.orange)
                Text("ORBIT SCAN").font(.system(size: 42, weight: .bold, design: .rounded)).tracking(4)
                Text("created by MH").foregroundStyle(.secondary)
                Text("Version 7").font(.footnote).foregroundStyle(.secondary)
                Spacer()
                NavigationLink("Scannen") { ContentView() }
                    .buttonStyle(.borderedProminent)
                Button(calibrated ? "Neu kalibrieren" : "App kalibrieren") { showCalibration = true }
                    .buttonStyle(.bordered)
                NavigationLink("Anleitung") { GuideView() }
                    .buttonStyle(.bordered)
                if let latest {
                    NavigationLink("Letzten Scan ansehen") { ViewerView(url: latest) }
                        .buttonStyle(.bordered)
                }
            }
            .controlSize(.large)
            .padding(32)
            .onAppear {
                latest = Self.newestScan()
                // Beim allerersten Start direkt zur Kalibrierung
                if !introSeen { introSeen = true; showCalibration = true }
            }
            .navigationDestination(isPresented: $showCalibration) { CalibrationView() }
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

struct GuideView: View {
    var body: some View {
        List {
            Section("Vorbereiten") {
                Text("Objekt frei hinstellen, am besten auf eine gemusterte Unterlage wie Zeitungspapier.")
                Text("Helles, gleichmäßiges Licht, auch von den Seiten.")
                Text("Glänzende, durchsichtige oder einfarbige Flächen werden schlecht erfasst. Kreppband kann helfen.")
            }
            Section("Scannen") {
                Text("„Neuer Scan“, Kreuz auf das Objekt richten und „Objekt erfassen“ tippen.")
                Text("Prüfen, ob der Rahmen das Objekt umschließt, dann „Aufnahme starten“.")
                Text("Nah dran bleiben (etwa 30 bis 60 cm) und langsam herumgehen.")
                Text("Eine Runde tief, eine schräg von oben.")
            }
            Section("Weitere Durchgänge") {
                Text("„Objekt umlegen“: Auf eine andere Seite legen, „Umgelegt, weiter“ tippen und neu erfassen.")
                Text("„Neue Runde ohne Umlegen“: Noch einmal aus anderer Höhe.")
                Text("Nicht in der Hand halten, sonst kommen die Finger mit ins Modell.")
            }
            Section("Abschließen") {
                Text("Ab 20 Fotos „Fertig“ tippen und die App während der Berechnung offen lassen.")
                Text("Zum Messen in der 3D-Ansicht „Messen“ wählen und zwei Punkte antippen.")
            }
        }
        .navigationTitle("Anleitung")
    }
}

struct CalibrationView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Einmal kalibrieren").font(.title.bold())
            Text("1. Nimm einen bedruckten Karton und miss eine Kante mit dem Lineal (mindestens 10 cm).")
            Text("2. Scanne den Karton und tippe danach „In 3D ansehen“.")
            Text("3. Tippe „Messen“ und dann beide Enden der gemessenen Kante an.")
            Text("4. Tippe „Echtes Maß“ und gib deinen Wert ein.")
            Text("Die Korrektur wird gespeichert und gilt für alle Scans.")
                .foregroundStyle(.secondary)
            Spacer()
            NavigationLink("Kalibrier-Scan starten") { ContentView() }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .frame(maxWidth: .infinity)
        }
        .padding(24)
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
    @State private var model = SCNNode()
    @State private var size = SCNVector3Zero   // unkalibriert, in Metern
    @State private var points: [SCNVector3] = []
    @State private var measuring = false
    @State private var asking = false
    @State private var input = ""
    @State private var export: URL?
    @AppStorage("calibration") private var factor = 1.0
    @AppStorage("calibrated") private var calibrated = false

    // Abstand der beiden Messpunkte in cm, unkalibriert
    private var rawDistance: Double? {
        guard points.count == 2 else { return nil }
        let a = points[0], b = points[1]
        let x = a.x - b.x, y = a.y - b.y, z = a.z - b.z
        return Double((x * x + y * y + z * z).squareRoot()) * 100
    }

    private func cm(_ meters: Float) -> String {
        String(format: "%.1f cm", Double(meters) * 100 * factor)
    }

    var body: some View {
        VStack(spacing: 8) {
            if loaded { SceneBox(scene: scene, camera: camera, target: target, model: model, onTap: tap) }
            else { Spacer() }
            if loaded {
                Text("Breite X \(cm(size.x)) · Tiefe Y \(cm(size.z)) · Höhe Z \(cm(size.y))")
                    .font(.footnote.monospacedDigit()).multilineTextAlignment(.center)
            }
            Text(info).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            HStack {
                Button(measuring ? "Messen beenden" : "Messen") {
                    measuring.toggle()
                    clearPoints()
                    info = measuring ? "Zwei Punkte am Modell antippen." : ""
                }
                if let d = rawDistance {
                    Text(String(format: "%.1f cm", d * factor)).monospacedDigit()
                    Button("Echtes Maß") { input = ""; asking = true }
                }
                if calibrated {
                    Button("Zurücksetzen") { factor = 1; calibrated = false; makeExport() }
                }
            }
            .font(.footnote).buttonStyle(.bordered)
            HStack {
                Slider(value: $percent, in: 10...200, step: 5)
                Text("\(Int(percent)) %").font(.footnote.monospacedDigit()).frame(width: 52, alignment: .trailing)
            }
            .padding(.horizontal)
            .onChange(of: percent) { _, value in
                let s = Float(value / 100)
                holder.scale = SCNVector3(s, s, s)
            }
            ShareLink("OBJ teilen", item: export ?? url)
        }
        .padding(.bottom)
        .navigationTitle("3D-Ansicht")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .alert("Echtes Maß in cm", isPresented: $asking) {
            TextField("z. B. 8,56", text: $input).keyboardType(.decimalPad)
            Button("Kalibrieren") { calibrate() }
            Button("Abbrechen", role: .cancel) {}
        }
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
        source.rootNode.childNodes.forEach { model.addChildNode($0) }
        // Grenzen aus allen Teilen mit Geometrie bestimmen
        let big0 = Float.greatestFiniteMagnitude
        var lo = SCNVector3(big0, big0, big0), hi = SCNVector3(-big0, -big0, -big0)
        model.enumerateHierarchy { node, _ in
            guard let g = node.geometry else { return }
            let (a, b) = g.boundingBox
            for x in [a.x, b.x] { for y in [a.y, b.y] { for z in [a.z, b.z] {
                let p = node.convertPosition(SCNVector3(x, y, z), to: model)
                lo = SCNVector3(min(lo.x, p.x), min(lo.y, p.y), min(lo.z, p.z))
                hi = SCNVector3(max(hi.x, p.x), max(hi.y, p.y), max(hi.z, p.z))
            } } }
        }
        guard hi.x >= lo.x else { info = "Kein Modell in der Datei."; return }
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

        size = SCNVector3(w, h, d)
        info = String(format: "Raster %.0f cm", step * 100)
        makeExport()
        loaded = true
    }

    private func clearPoints() {
        points = []
        holder.childNodes.filter { $0.name == "punkt" }.forEach { $0.removeFromParentNode() }
    }

    private func tap(_ world: SCNVector3) {
        guard measuring else { return }
        if points.count == 2 { clearPoints() }
        let local = holder.convertPosition(world, from: nil)
        points.append(local)
        let dot = SCNNode(geometry: SCNSphere(radius: CGFloat(max(size.x, size.y, size.z)) / 80))
        dot.geometry?.firstMaterial?.diffuse.contents = UIColor.systemOrange
        dot.geometry?.firstMaterial?.lightingModel = .constant
        dot.name = "punkt"
        dot.position = local
        holder.addChildNode(dot)
    }

    private func calibrate() {
        guard let d = rawDistance, d > 0,
              let real = Double(input.replacingOccurrences(of: ",", with: ".")), real > 0 else { return }
        factor = real / d
        calibrated = true
        info = String(format: "Kalibriert: Korrektur %+.1f %%", (factor - 1) * 100)
        makeExport()
    }

    // Kopie der OBJ mit kalibriertem Maßstab zum Teilen
    private func makeExport() {
        guard factor != 1, let text = try? String(contentsOf: url, encoding: .utf8) else { export = nil; return }
        let lines = text.components(separatedBy: "\n").map { line -> String in
            let parts = line.split(separator: " ")
            guard parts.first == "v", parts.count >= 4 else { return line }
            let v = parts[1...3].compactMap { Double($0) }
            guard v.count == 3 else { return line }
            return "v \(v[0] * factor) \(v[1] * factor) \(v[2] * factor)"
        }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("kalibriert-" + url.lastPathComponent)
        do {
            try lines.joined(separator: "\n").write(to: out, atomically: true, encoding: .utf8)
            export = out
        } catch {
            export = nil
        }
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
    let model: SCNNode
    let onTap: (SCNVector3) -> Void

    @MainActor final class Coordinator: NSObject {
        var parent: SceneBox
        init(_ parent: SceneBox) { self.parent = parent }

        @objc func tap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? SCNView else { return }
            let hits = view.hitTest(gesture.location(in: view), options: [.rootNode: parent.model])
            if let hit = hits.first { parent.onTap(hit.worldCoordinates) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = scene
        view.pointOfView = camera
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        view.defaultCameraController.target = target
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap)))
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) { context.coordinator.parent = self }
}
