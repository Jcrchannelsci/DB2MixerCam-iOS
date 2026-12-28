import SwiftUI
import UIKit
import Darwin

struct ContentView: View {
    @StateObject private var cam = CameraController()
    @State private var showPip = false
    @State private var showOrient = false
    @State private var showNetwork = false
    @State private var showHelp = false

    var body: some View {
        ZStack {
            Color(red: 0.03, green: 0.06, blue: 0.11).ignoresSafeArea()
            CameraPreviewView(coordinator: cam.preview).ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                bottomBar
            }
        }
        .preferredColorScheme(.dark)
        .statusBar(hidden: true)
        .onAppear { cam.start() }
        .sheet(isPresented: $showPip) { PipSheet(cam: cam) }
        .sheet(isPresented: $showOrient) { OrientSheet(cam: cam) }
        .sheet(isPresented: $showNetwork) { NetworkSheet(cam: cam) }
        .sheet(isPresented: $showHelp) { HelpSheet() }
    }

    private func barButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(red: 0.09, green: 0.21, blue: 0.32)))
        }
        .buttonStyle(.plain)
    }

    private var topBar: some View {
        HStack(spacing: 6) {
            Text("DB2MixerCam")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(.white)
            Spacer(minLength: 4)
            Text(cam.batteryText)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white)
                .padding(.trailing, 4)
            barButton("PIP") { showPip = true }
            barButton("Miroir") {
                cam.mirrorEffect.toggle()
                cam.status = "Cadrage : \(cam.orientationLabel())"
            }
            barButton("Cadrage") { showOrient = true }
            barButton("Réseau / PC") { showNetwork = true }
            barButton("Aide") { showHelp = true }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color(red: 0.03, green: 0.08, blue: 0.15).opacity(0.86))
    }

    private var bottomBar: some View {
        VStack(spacing: 5) {
            HStack {
                Text(cam.status)
                    .font(.system(size: 12))
                    .foregroundColor(.white)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Text(String(format: "Zoom ×%.1f", cam.zoomFactor))
                    .font(.system(size: 12))
                    .foregroundColor(.white)
                    .frame(width: 76, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { Double(cam.zoomFactor) },
                        set: { cam.setZoom(CGFloat($0)) }
                    ),
                    in: 1.0...Double(max(1.0, cam.zoomMax))
                )
                .accentColor(Color(red: 0.2, green: 0.75, blue: 0.75))
            }
            HStack(spacing: 6) {
                barButton(cam.isRecording ? "⏹ Stop vidéo" : "🎬 Filmer") { cam.toggleRecord() }
                barButton("📷 Photo") { cam.takePhoto() }
                barButton("🔄 Avant / Arrière") { cam.switchCamera() }
                barButton(cam.torchOn ? "🔦 Torche ON" : "🔦 Torche") { cam.toggleTorch() }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color(red: 0.03, green: 0.08, blue: 0.15).opacity(0.86))
    }
}

// MARK: - Panneau PIP
struct PipSheet: View {
    @ObservedObject var cam: CameraController
    @Environment(\.presentationMode) private var presentation
    @State private var pickKind: MediaPicker.Kind?

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Incrustation PIP")) {
                    Toggle("Activer le PIP (incrustation sur la caméra)", isOn: $cam.pipOn)
                    Picker("Source à incruster", selection: $cam.pipType) {
                        Text("Image fixe").tag("image")
                        Text("Vidéo muette").tag("video")
                    }
                    .pickerStyle(SegmentedPickerStyle())
                    Text("Image enregistrée : \(cam.pipImageAvailable ? "OUI" : "non")   ·   Vidéo enregistrée : \(cam.pipVideoAvailable ? "OUI" : "non")")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                    Button("Choisir une image à incruster…") { pickKind = .image }
                    Button("Choisir une vidéo à incruster…") { pickKind = .video }
                }
                Section(header: Text("Position et taille")) {
                    Picker("Position", selection: $cam.pipPos) {
                        Text("Haut-droite").tag(0)
                        Text("Haut-gauche").tag(1)
                        Text("Bas-gauche").tag(2)
                        Text("Bas-droite").tag(3)
                    }
                    HStack {
                        Text("Taille : \(cam.pipSize) % de la largeur")
                        Slider(
                            value: Binding(
                                get: { Double(cam.pipSize) },
                                set: { cam.pipSize = Int($0.rounded()) }
                            ),
                            in: 15...50,
                            step: 5
                        )
                    }
                }
                Section {
                    Text("Image : PNG / JPEG / HEIC de la galerie (la transparence PNG est conservée). Vidéo : lue en boucle et SANS SON pour ne pas remplacer le micro. L'incrustation apparaît dans l'aperçu, les photos et les vidéos enregistrées. Pilotable aussi depuis la télécommande (PIP, Source image, Source vidéo, Coin, Taille).")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
            }
            .navigationBarTitle("PIP / Incrustation", displayMode: .inline)
            .navigationBarItems(trailing: Button("Fermer") { presentation.wrappedValue.dismiss() })
            .sheet(item: $pickKind) { kind in
                MediaPicker(kind: kind) { res in
                    pickKind = nil
                    switch res {
                    case .image(let ui): cam.setPipImage(ui)
                    case .video(let url): cam.setPipVideo(url: url)
                    case .none: break
                    }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

// MARK: - Panneau Orientation / Miroir
struct OrientSheet: View {
    @ObservedObject var cam: CameraController
    @Environment(\.presentationMode) private var presentation

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Orientation de l'image caméra")) {
                    Picker("Mode", selection: $cam.orientMode) {
                        Text("Automatique (recommandé)").tag(0)
                        Text("Retourner l'image (180°)").tag(1)
                        Text("Rotation +90° (secours)").tag(2)
                        Text("Rotation +270° (secours)").tag(3)
                    }
                }
                Section(header: Text("Miroir")) {
                    Toggle("Image en miroir gauche ↔ droite (comme une glace)", isOn: $cam.mirrorEffect)
                    Toggle("Retourner haut ↔ bas", isOn: $cam.flipV)
                }
                Section {
                    Text("Par défaut : Automatique et PAS de miroir. L'image est à l'endroit, un objet à droite reste à droite et les écritures filmées sont lisibles. La rotation suit le sens du téléphone. Le réglage est immédiat, même pendant un enregistrement.")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
            }
            .navigationBarTitle("🪞 Orientation / Miroir", displayMode: .inline)
            .navigationBarItems(trailing: Button("Fermer") { presentation.wrappedValue.dismiss() })
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

// MARK: - Panneau Réseau / Télécommande
struct NetworkSheet: View {
    @ObservedObject var cam: CameraController
    @Environment(\.presentationMode) private var presentation

    private func localIP() -> String {
        var address = "adresse IP de l'iPhone"
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return address }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            let flags = Int32(p.pointee.ifa_flags)
            let addr = p.pointee.ifa_addr
            if (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0, let sa = addr, sa.pointee.sa_family == UInt8(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let s = String(cString: host)
                    if s.hasPrefix("192.") || s.hasPrefix("10.") || s.hasPrefix("172.") {
                        address = s
                        break
                    }
                    if address.contains("IP") { address = s }
                }
            }
            ptr = p.pointee.ifa_next
        }
        return address
    }

    var body: some View {
        NavigationView {
            List {
                Section(header: Text("Télécommande DB2MixerCam (tablette)")) {
                    Text(cam.remoteRunning ? "Télécommande active sur le Wi-Fi privé." : "Télécommande inactive.")
                        .foregroundColor(cam.remoteRunning ? .green : .orange)
                    Text("Adresse : http://\(localIP()):\(CameraController.remotePort)")
                        .font(.system(.body, design: .monospaced))
                    Text("Code : \(cam.remoteToken)")
                        .font(.system(.title3, design: .monospaced))
                        .bold()
                    Button("Ouvrir la page dans Safari") {
                        if let url = URL(string: "http://127.0.0.1:\(CameraController.remotePort)") {
                            UIApplication.shared.open(url)
                        }
                    }
                    Text("Ouvrez l'adresse ci-dessus dans le navigateur d'une tablette ou d'un autre téléphone connecté au MÊME Wi-Fi, puis saisissez le code.")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
                Section(header: Text("Commandes disponibles")) {
                    Text("Connexion PC (non incluse) · Avant / Arrière · Photo · Filmer / Arrêter · Zoom ×1 / ×2 / + / − · Torche · Arrêter · PIP (basculer) · Source image · Source vidéo · Coin suivant · Taille suivante · Miroir gauche/droite · Miroir haut/bas · Rotation suivante · Auto sans miroir · Actualiser.")
                        .font(.system(size: 13))
                    Text("Aucune clé de diffusion ne quitte l'iPhone. Ne pas exposer ce port à Internet. Désactiver la télécommande après usage (fermer l'application).")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
            }
            .navigationBarTitle("Réseau / Télécommande", displayMode: .inline)
            .navigationBarItems(trailing: Button("Fermer") { presentation.wrappedValue.dismiss() })
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

// MARK: - Panneau Aide
struct HelpSheet: View {
    @Environment(\.presentationMode) private var presentation

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("DB2MixerCam 1.1.0 (iOS)")
                        .font(.title2).bold()
                    Text(helpText)
                        .font(.system(size: 14))
                }
                .padding(16)
            }
            .navigationBarTitle("Aide DB2MixerCam", displayMode: .inline)
            .navigationBarItems(trailing: Button("Fermer") { presentation.wrappedValue.dismiss() })
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}
