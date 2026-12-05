import SwiftUI
import EasyIPCore

struct ContentView: View {
    @EnvironmentObject var m: Model
    @State private var askAuto = false
    @State private var showLog = true

    var body: some View {
        VStack(spacing: 0) {
            HeaderView()
            BrandStripe()
            if m.onlyWiFi {
                Callout(systemImage: "wifi.exclamationmark", color: Brand.warning,
                        text: tr("Le Mac n'est relié qu'en Wi-Fi : le broadcast vers les caméras est souvent bloqué. Branchez un câble Ethernet sur le même switch que les caméras.",
                                 "The Mac is only on Wi-Fi: broadcast to the cameras is often blocked. Plug an Ethernet cable into the same switch as the cameras."))
                    .padding([.horizontal, .top], 12)
            }
            ForEach(Array(m.overlappingInterfaces.enumerated()), id: \.offset) { _, pair in
                let (a, b) = pair
                Callout(systemImage: "arrow.triangle.branch", color: Brand.warning,
                        text: tr("\(a.displayName) (\(a.name)) et \(b.displayName) (\(b.name)) utilisent le même réseau \(a.prefix <= b.prefix ? a.cidrText : b.cidrText) : choisissez dans le menu « Interface » de la barre d'outils celle par laquelle l'app doit agir.",
                                 "\(a.displayName) (\(a.name)) and \(b.displayName) (\(b.name)) use the same network \(a.prefix <= b.prefix ? a.cidrText : b.cidrText): choose in the toolbar's “Interface” menu which one the app should use."))
                    .padding([.horizontal, .top], 12)
            }
            ForEach(m.brokenInterfaces) { i in
                Callout(systemImage: "exclamationmark.octagon.fill", color: Brand.error,
                        text: tr("\(i.displayName) (\(i.name)) a le masque \(uintToIP(i.mask)) : macOS ne peut pas y envoyer de broadcast, donc ni recherche ni changement d'IP par cette interface. Dans Réglages Système › Réseau › \(i.displayName) › Détails › TCP/IP, réglez le masque sur 255.255.255.0 (par exemple).",
                                 "\(i.displayName) (\(i.name)) has subnet mask \(uintToIP(i.mask)): macOS cannot broadcast on it, so no search or IP change through this interface. In System Settings › Network › \(i.displayName) › Details › TCP/IP, set the mask to 255.255.255.0 (for example)."))
                    .padding([.horizontal, .top], 12)
            }
            if m.chosenMissing {
                Callout(systemImage: "cable.connector.slash", color: Brand.error,
                        text: tr("L'interface choisie (\(m.chosenIface)) n'est pas active : câble débranché, adaptateur retiré ou Wi-Fi coupé. Rebranchez-la, ou choisissez une autre interface dans la barre d'outils.",
                                 "The chosen interface (\(m.chosenIface)) is not active: cable unplugged, adapter removed or Wi-Fi off. Reconnect it, or choose another interface in the toolbar."))
                    .padding([.horizontal, .top], 12)
            }
            if m.interfaces.isEmpty {
                Callout(systemImage: "cable.connector.slash", color: Brand.error,
                        text: tr("Aucune interface réseau active (en0, en1…) avec une adresse IPv4. Branchez le câble Ethernet ou donnez une IP fixe au Mac.",
                                 "No active network interface (en0, en1…) with an IPv4 address. Plug in the Ethernet cable or give the Mac a fixed IP."))
                    .padding([.horizontal, .top], 12)
            }
            HSplitView {
                CameraTable()
                    .frame(minWidth: 600, maxWidth: .infinity, maxHeight: .infinity)
                DetailPanel()
                    .frame(minWidth: 310, idealWidth: 330, maxWidth: 420, maxHeight: .infinity)
            }
            Divider()
            LogPanel(expanded: $showLog)
            Divider()
            StatusBar()
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                InterfacePicker()
                Button { m.scan() } label: { Label(tr("Rechercher", "Scan"), systemImage: "arrow.clockwise") }
                    .help(tr("Relancer la recherche (⌘R)", "Search again (⌘R)"))
                Button { askAuto = true } label: {
                    Label(tr("Tout mettre dans le réseau du Mac", "Move all into the Mac's network"), systemImage: "arrow.triangle.merge")
                }
                .disabled(m.busy || m.outsideCount == 0)
                .help(tr("Donner à chaque caméra hors réseau une adresse libre dans le réseau de l'interface qui la relie au Mac.", "Give each camera outside the network a free address in the network of the interface connecting it to the Mac."))
                Picker(selection: $m.lang) {
                    Text("Français").tag("fr")
                    Text("English").tag("en")
                } label: { Label(tr("Langue", "Language"), systemImage: "globe") }
                .frame(width: 110)
            }
        }
        .alert(tr("Mettre toutes les caméras dans le réseau du Mac ?", "Move all cameras into the Mac's network?"), isPresented: $askAuto) {
            Button(tr("Continuer", "Continue")) { m.autoAssign() }
            Button(tr("Annuler", "Cancel"), role: .cancel) {}
        } message: {
            Text(plural(m.outsideCount, "caméra hors réseau recevra", "caméras hors réseau recevront", "camera outside the network will get", "cameras outside the network will get")
                 + tr(" une adresse libre dans le réseau de l'interface du Mac qui la relie.", " a free address in the network of the Mac interface connecting it."))
        }
        .alert(tr("Changement d'adresse non confirmé", "Address change not confirmed"),
               isPresented: Binding(get: { m.failAlert != nil }, set: { if !$0 { m.failAlert = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(m.failAlert ?? "")
        }
        .onAppear { m.start() }
    }
}

// MARK: - En-tête

struct HeaderView: View {
    @EnvironmentObject var m: Model

    var body: some View {
        HStack(spacing: 14) {
            BrandLogo(height: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text("EasyIP Mac").font(.title2.weight(.semibold))
                Text(tr("Recherche et adressage IP des caméras PTZ Panasonic AW-HE / AW-UE",
                        "Find and re-address Panasonic AW-HE / AW-UE PTZ cameras"))
                    .font(.callout).foregroundColor(.secondary)
            }
            Spacer()
            HStack(spacing: 8) {
                Counter(value: m.cameras.count, label: tr("détectées", "found"), color: Brand.accent)
                Counter(value: m.cameras.count - m.outsideCount, label: tr("dans le réseau", "in network"), color: Brand.ok)
                Counter(value: m.outsideCount, label: tr("hors réseau", "outside"), color: Brand.warning)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }
}

struct Counter: View {
    let value: Int
    let label: String
    let color: Color

    var body: some View {
        VStack(spacing: 0) {
            Text("\(value)").font(.title2.weight(.bold).monospacedDigit()).foregroundColor(color)
            Text(label).font(.caption2).foregroundColor(.secondary)
        }
        .frame(minWidth: 74)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 8).fill(color.opacity(0.10)))
    }
}

// MARK: - Tableau des caméras

struct CameraTable: View {
    @EnvironmentObject var m: Model

    var body: some View {
        Table(m.sortedCameras, selection: $m.selected, sortOrder: $m.sortOrder) {
            TableColumn("") { c in StateIcon(compatible: m.isCompatible(c), op: m.ops[c.mac]) }
                .width(22)
            TableColumn(tr("Caméra", "Camera"), value: \Camera.displayName) { c in
                HStack(spacing: 6) {
                    Text(c.displayName).fontWeight(.medium)
                    if !c.title.isEmpty && c.title != c.displayName {
                        Text(c.title).foregroundColor(.secondary)
                    }
                }
                .lineLimit(1)
            }
            .width(min: 130, ideal: 170)
            TableColumn(tr("Adresse IP", "IP address"), value: \Camera.ipValue) { c in
                Text(c.ip).font(.body.monospacedDigit())
                    .foregroundColor(m.isCompatible(c) ? .primary : Brand.warning)
            }
            .width(min: 105, ideal: 115)
            TableColumn(tr("Passerelle", "Gateway"), value: \Camera.gw) { c in
                Text(c.gw).font(.body.monospacedDigit())
            }
            .width(min: 105, ideal: 115)
            TableColumn(tr("Adresse MAC", "MAC address"), value: \Camera.mac) { c in
                Text(c.mac).font(.system(.body, design: .monospaced)).foregroundColor(.secondary)
            }
            .width(min: 135, ideal: 145)
        }
        .overlay {
            if m.cameras.isEmpty { EmptyState() }
        }
    }
}

/// Icône d'état d'une ligne du tableau. Reçoit ses valeurs en paramètres : les cellules d'un Table
/// macOS ne reçoivent pas toujours les environmentObject (plantage constaté en 1.1.0).
struct StateIcon: View {
    let compatible: Bool
    let op: CameraOp?

    var body: some View {
        switch op {
        case .running?:
            ProgressView().controlSize(.small).scaleEffect(0.7)
        case .failed?:
            Image(systemName: "xmark.octagon.fill").foregroundColor(Brand.error)
                .help(tr("Le dernier changement d'adresse n'a pas été confirmé.", "The last address change was not confirmed."))
        default:
            if compatible {
                Image(systemName: "checkmark.circle.fill").foregroundColor(Brand.ok)
                    .help(tr("Dans le réseau du Mac", "In the Mac's network"))
            } else {
                Image(systemName: "exclamationmark.triangle.fill").foregroundColor(Brand.warning)
                    .help(tr("Hors du réseau du Mac : joignable seulement par EasyIP", "Outside the Mac's network: only reachable through EasyIP"))
            }
        }
    }
}

struct EmptyState: View {
    var body: some View {
        VStack(spacing: 10) {
            ProgressView()
            Text(tr("Recherche des caméras…", "Searching for cameras…")).font(.headline)
            Text(tr("Les caméras diffusent leur configuration toutes les 5 secondes.\nVérifiez que le Mac est relié en Ethernet au même switch qu'elles.",
                    "Cameras broadcast their configuration every 5 seconds.\nMake sure the Mac is wired to the same switch as the cameras."))
                .font(.callout).foregroundColor(.secondary).multilineTextAlignment(.center)
        }
        .padding(30)
    }
}

// MARK: - Journal et barre d'état

struct LogPanel: View {
    @EnvironmentObject var m: Model
    @Binding var expanded: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { withAnimation { expanded.toggle() } } label: {
                    Label(tr("Journal", "Log") + " (\(m.log.count))", systemImage: expanded ? "chevron.down" : "chevron.right")
                        .font(.callout.weight(.medium))
                }
                .buttonStyle(.plain)
                Spacer()
                if expanded {
                    Button(tr("Copier", "Copy")) { m.copyLog() }.disabled(m.log.isEmpty)
                    Button(tr("Effacer", "Clear")) { m.log.removeAll() }.disabled(m.log.isEmpty)
                }
            }
            .controlSize(.small)
            .padding(.horizontal, 12).padding(.vertical, 6)
            if expanded {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(m.log) { e in
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Image(systemName: icon(e.level)).foregroundColor(color(e.level)).font(.caption)
                                    Text(e.line).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                                }
                                .id(e.id)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.bottom, 6)
                    }
                    .frame(height: 96)
                    .onChange(of: m.log.count) { _ in
                        if let last = m.log.last { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
        }
    }

    func icon(_ l: LogEntry.Level) -> String {
        switch l {
        case .info: return "info.circle"
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }
    func color(_ l: LogEntry.Level) -> Color {
        switch l {
        case .info: return .secondary
        case .success: return Brand.ok
        case .warning: return Brand.warning
        case .error: return Brand.error
        }
    }
}

/// Choix de l'interface sur laquelle l'app agit : automatique (toutes) ou une seule (LAN, Wi-Fi…).
struct InterfacePicker: View {
    @EnvironmentObject var m: Model

    var body: some View {
        Picker(selection: $m.chosenIface) {
            Text(tr("Interface : automatique", "Interface: automatic")).tag("")
            Divider()
            ForEach(m.interfaces) { i in
                Text("\(i.isWiFi ? "Wi-Fi" : "LAN") · \(i.name) · \(i.ipText)").tag(i.name)
            }
            if m.chosenMissing {
                Text(tr("\(m.chosenIface) (inactive)", "\(m.chosenIface) (inactive)")).tag(m.chosenIface)
            }
        } label: { Text(tr("Interface", "Interface")) }
        .pickerStyle(.menu)
        .labelsHidden()
        .frame(width: 250)
        .disabled(m.busy)
        .help(tr("Interface du Mac utilisée pour rechercher et modifier les caméras.", "Mac interface used to find and change the cameras."))
    }
}

struct StatusBar: View {
    @EnvironmentObject var m: Model

    var body: some View {
        HStack(spacing: 8) {
            if let a = m.activity {
                ProgressView().controlSize(.small).scaleEffect(0.6).frame(width: 14, height: 14)
                Text(a)
            } else {
                Text(tr("Interfaces :", "Interfaces:")).foregroundColor(.secondary)
                ForEach(m.interfaces) { i in
                    let active = m.activeInterfaces.contains(i)
                    HStack(spacing: 3) {
                        Image(systemName: i.isWiFi ? "wifi" : "cable.connector")
                            .foregroundColor(m.brokenInterfaces.contains(i) ? Brand.error : .secondary)
                        Text("\(i.displayName) (\(i.name)) \(i.ipText)/\(i.prefix)")
                            .fontWeight(active && !m.chosenIface.isEmpty ? .semibold : .regular)
                    }
                    .opacity(active ? 1 : 0.45)
                    .help(m.brokenInterfaces.contains(i) ? tr("Envoi impossible sur cette interface", "Cannot send on this interface") : "")
                }
            }
            Spacer()
            Text("v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev") · Pan-Optes")
                .foregroundColor(.secondary)
        }
        .font(.caption)
        .padding(.horizontal, 12).padding(.vertical, 5)
    }
}
