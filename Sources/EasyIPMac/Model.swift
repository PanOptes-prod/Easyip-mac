import SwiftUI
import AppKit
import EasyIPCore

struct LogEntry: Identifiable {
    enum Level { case info, success, warning, error }
    let id = UUID()
    let date: Date
    let level: Level
    let text: String

    var line: String {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        return "\(f.string(from: date))  \(text)"
    }
}

/// État d'une opération de changement d'IP pour une caméra.
enum CameraOp: Equatable {
    case running(String)   // étape en cours
    case success(String)   // nouvelle IP
    case failed(String)    // raison
}

final class Model: ObservableObject {
    @Published var cameras: [Camera] = []
    @Published var interfaces: [NetIface] = []
    @Published var log: [LogEntry] = []
    @Published var busy = false
    @Published var activity: String? = nil
    @Published var ops: [String: CameraOp] = [:]
    @Published var sortOrder: [KeyPathComparator<Camera>] = [KeyPathComparator(\Camera.ipValue)]
    @Published var selected: String? = nil {
        didSet { if selected != oldValue { fillForm() } }
    }
    @Published var ip = ""
    @Published var mask = ""
    @Published var gw = ""
    @Published var failAlert: String? = nil
    /// Interfaces sur lesquelles macOS refuse d'envoyer le broadcast (nom → message d'erreur).
    @Published var sendFailures: [String: String] = [:]
    @Published var now = Date()
    @Published var lang: String = appLang {
        didSet {
            appLang = lang
            UserDefaults.standard.set(lang, forKey: "lang")
        }
    }

    /// Interface choisie dans la barre d'outils ("" = automatique : toutes les interfaces).
    /// Mémorisée d'un lancement à l'autre (sauf pendant les tests).
    @Published var chosenIface: String = Model.persist ? (UserDefaults.standard.string(forKey: "activeIface") ?? "") : "" {
        didSet {
            guard chosenIface != oldValue else { return }
            if Model.persist { UserDefaults.standard.set(chosenIface, forKey: "activeIface") }
            lock.lock(); filterIface = chosenIface; store.removeAll(); lock.unlock()
            cameras = []
            selected = nil
            info(chosenIface.isEmpty
                 ? tr("Interface : automatique (toutes les interfaces).", "Interface: automatic (all interfaces).")
                 : tr("Interface : \(ifaceLabel(chosenIface)) uniquement.", "Interface: \(ifaceLabel(chosenIface)) only."))
            scan()
        }
    }
    private static let persist = !CommandLine.arguments.contains("--integration-test") && !CommandLine.arguments.contains("--demo")
    /// Copie de chosenIface lisible depuis les threads réseau (protégée par `lock`).
    private var filterIface = ""

    private var sockets: [String: IfaceSocket] = [:]
    private var store: [String: Camera] = [:]
    private var acks: Set<String> = []
    private let lock = NSLock()
    private var timer: Timer?
    private var clock: Timer?

    /// Mode démo (« --demo ») : caméras fictives, aucun accès réseau. Sert aux captures d'écran.
    let demo = CommandLine.arguments.contains("--demo")

    // MARK: Démarrage et boucle de recherche

    func start() {
        if demo { startDemo(); return }
        guard timer == nil else { return }
        lock.lock(); filterIface = chosenIface; lock.unlock()
        refreshInterfaces()
        scan()
        info(chosenIface.isEmpty
             ? tr("Recherche des caméras Panasonic sur toutes les interfaces…", "Searching for Panasonic cameras on all interfaces…")
             : tr("Recherche des caméras Panasonic sur \(chosenIface) uniquement…", "Searching for Panasonic cameras on \(chosenIface) only…"))
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.tick() }
        clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.now = Date() }
    }

    private func startDemo() {
        let iface = NetIface(name: "en7", displayName: "Ethernet USB", isWiFi: false, index: 0,
                             mac: [0, 0, 0, 0, 0, 0], ip: ipToUInt("192.168.0.240")!, mask: ipToUInt("255.255.255.0")!)
        let demoWifi = NetIface(name: "en0", displayName: "Wi-Fi", isWiFi: true, index: 0,
                                mac: [0, 0, 0, 0, 0, 0], ip: ipToUInt("192.168.1.25")!, mask: ipToUInt("255.255.255.0")!)
        interfaces = [iface, demoWifi]
        let now = Date()
        func cam(_ mac: String, _ ip: String, _ gw: String, _ model: String, _ title: String, _ age: Double) -> Camera {
            Camera(mac: mac, ip: ip, mask: "255.255.255.0", gw: gw, model: model, title: title,
                   tags: [:], iface: "en7", lastSeen: now.addingTimeInterval(-age))
        }
        cameras = [cam("A8:13:74:2E:01:A4", "192.168.0.10", "192.168.0.254", "AW-UE150", "CAM1:SCENE", 1),
                   cam("A8:13:74:2E:07:3C", "192.168.0.11", "192.168.0.254", "AW-UE100", "CAM2:JARDIN", 3),
                   cam("A8:13:74:BF:84:2C", "10.0.0.50", "10.0.0.1", "AW-HE40-4", "CAM3:PUBLIC", 2),
                   cam("A8:13:74:C1:22:9B", "192.168.0.12", "192.168.0.254", "AW-HE130", "CAM4:COUR", 4)]
        selected = "A8:13:74:BF:84:2C"
        ip = "192.168.0.201"; mask = "255.255.255.0"; gw = "192.168.0.254"
        for e in [(LogEntry.Level.info, "Recherche des caméras Panasonic sur toutes les interfaces Ethernet…"),
                  (.info, "Caméra détectée : AW-UE150 A8:13:74:2E:01:A4 en 192.168.0.10 (via en7)"),
                  (.info, "Caméra détectée : AW-HE40-4 A8:13:74:BF:84:2C en 10.0.0.50 (via en7)"),
                  (.success, "✔︎ AW-HE130 A8:13:74:C1:22:9B est maintenant en 192.168.0.12")] {
            log.append(LogEntry(date: now, level: e.0, text: appLang == "fr" ? e.1 : e.1
                .replacingOccurrences(of: "Recherche des caméras Panasonic sur toutes les interfaces Ethernet…", with: "Searching for Panasonic cameras on all Ethernet interfaces…")
                .replacingOccurrences(of: "Caméra détectée", with: "Camera found")
                .replacingOccurrences(of: "est maintenant en", with: "is now at")
                .replacingOccurrences(of: " en ", with: " at ")))
        }
        ops["A8:13:74:C1:22:9B"] = .success("192.168.0.12")

        // « --demo --stress » : change d'interface et d'état en boucle, comme un câble branché/débranché.
        if CommandLine.arguments.contains("--stress") {
            let wifi = NetIface(name: "en0", displayName: "Wi-Fi", isWiFi: true, index: 0,
                                mac: [0, 0, 0, 0, 0, 0], ip: ipToUInt("192.168.0.125")!, mask: ipToUInt("255.255.255.0")!)
            let usb32 = NetIface(name: "en8", displayName: "USB LAN", isWiFi: false, index: 0,
                                 mac: [0, 0, 0, 0, 0, 0], ip: ipToUInt("192.168.0.238")!, mask: 0xFFFF_FFFF)
            var n = 0
            timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
                guard let self = self else { return }
                n += 1
                self.interfaces = n % 3 == 0 ? [iface, wifi] : (n % 3 == 1 ? [wifi, usb32] : [usb32])
                let mac = self.cameras[n % self.cameras.count].mac
                self.ops[mac] = n % 2 == 0 ? .running("…") : nil
                if n % 4 == 0 { self.cameras.shuffle() }
                if n % 7 == 0 { self.cameras.removeLast() } else if self.cameras.count < 4 {
                    self.cameras.append(cam("A8:13:74:00:00:\(String(format: "%02X", n % 256))", "10.1.1.\(n % 250)", "10.1.1.1", "AW-UE80", "CAM:X", 0))
                }
                if n == 1 { print("stress: running") }
            }
        }
    }

    private func tick() {
        refreshInterfaces()
        scan()
        lock.lock()
        let now = Date()
        let gone = store.values.filter { now.timeIntervalSince($0.lastSeen) >= 25 }
        for c in gone { store[c.mac] = nil }
        lock.unlock()
        for c in gone { warn(tr("\(c.displayName) (\(c.mac)) ne répond plus.", "\(c.displayName) (\(c.mac)) is no longer responding.")) }
        publish()
    }

    func refreshInterfaces() {
        let list = listInterfaces()
        lock.lock()
        for i in list where sockets[i.name] == nil || sockets[i.name]!.iface != i {
            sockets[i.name]?.stop()
            if let s = IfaceSocket(iface: i) {
                s.onPacket = { [weak self] bytes, iface in self?.handle(bytes, iface) }
                s.start()
                sockets[i.name] = s
            } else {
                sockets[i.name] = nil
            }
        }
        let names = Set(list.map { $0.name })
        for (n, s) in sockets where !names.contains(n) { s.stop(); sockets[n] = nil }
        lock.unlock()
        DispatchQueue.main.async {
            if self.interfaces != list { self.interfaces = list }
        }
    }

    func scan() {
        if demo { return }
        lock.lock()
        let f = filterIface
        let socks = sockets.values.filter { f.isEmpty || $0.iface.name == f }
        lock.unlock()
        var failures: [String: String] = [:]
        for s in socks {
            if !s.sendBroadcast(Proto.buildGet(pcMac: s.iface.mac, pcIP: ipBytes(s.iface.ipText) ?? [0, 0, 0, 0])) {
                failures[s.iface.name] = s.lastErrorText
            }
        }
        DispatchQueue.main.async {
            for (name, err) in failures where self.sendFailures[name] == nil {
                self.warn(tr("Impossible d'envoyer sur \(name) (\(err)). Vérifiez le masque de sous-réseau de cette interface.",
                             "Cannot send on \(name) (\(err)). Check this interface's subnet mask."))
            }
            if self.sendFailures != failures { self.sendFailures = failures }
        }
    }

    private func handle(_ bytes: [UInt8], _ iface: NetIface) {
        guard let p = Proto.parse(bytes) else { return }
        lock.lock(); let f = filterIface; lock.unlock()
        if !f.isEmpty && iface.name != f { return }   // interface non choisie : ignorée
        if p.type == Proto.typeSetAck {
            lock.lock(); acks.insert(macString(p.dst)); lock.unlock()
            return
        }
        guard p.type == Proto.typeAnnounce || p.type == Proto.typeGetReply,
              let cam = Proto.camera(from: p, iface: iface.name) else { return }
        lock.lock()
        let isNew = store[cam.mac] == nil
        store[cam.mac] = cam
        lock.unlock()
        if isNew { info(tr("Caméra détectée : \(cam.displayName) \(cam.mac) en \(cam.ip) (via \(iface.name))", "Camera found: \(cam.displayName) \(cam.mac) at \(cam.ip) (via \(iface.name))")) }
        publish()
    }

    private func publish() {
        lock.lock()
        let list = Array(store.values)
        lock.unlock()
        DispatchQueue.main.async { self.cameras = list }
    }

    func camera(_ mac: String) -> Camera? {
        lock.lock(); defer { lock.unlock() }
        return store[mac]
    }

    // MARK: Données affichées

    var sortedCameras: [Camera] { cameras.sorted(using: sortOrder) }
    var selectedCamera: Camera? { cameras.first(where: { $0.mac == selected }) }

    /// Interface du Mac par laquelle la caméra est reliée (celle d'où arrivent ses paquets).
    func iface(of c: Camera) -> NetIface? { interfaces.first(where: { $0.name == c.iface }) }
    /// La caméra est dans le réseau de l'interface qui la relie au Mac.
    func isCompatible(_ c: Camera) -> Bool { iface(of: c)?.contains(c.ip) ?? false }
    var outsideCount: Int { cameras.filter { !isCompatible($0) }.count }

    /// Interfaces sur lesquelles l'app agit : celle choisie, ou toutes en automatique.
    var activeInterfaces: [NetIface] { chosenIface.isEmpty ? interfaces : interfaces.filter { $0.name == chosenIface } }
    /// L'interface choisie n'est plus active (câble débranché, adaptateur retiré, Wi-Fi coupé).
    var chosenMissing: Bool { !chosenIface.isEmpty && !interfaces.contains { $0.name == chosenIface } }
    func ifaceLabel(_ name: String) -> String {
        interfaces.first { $0.name == name }.map { "\($0.displayName) (\($0.name))" } ?? name
    }

    /// Interfaces actives sans broadcast possible (masque /31 ou /32, ou envoi refusé par macOS).
    var brokenInterfaces: [NetIface] { activeInterfaces.filter { $0.prefix >= 31 || sendFailures[$0.name] != nil } }
    /// Interfaces utilisables qui partagent un même réseau (ex. Wi-Fi et Ethernet tous deux en 192.168.0.x).
    var overlappingInterfaces: [(NetIface, NetIface)] {
        guard chosenIface.isEmpty else { return [] }   // interface choisie : plus d'ambiguïté pour l'app
        let ok = interfaces.filter { $0.prefix < 31 && !$0.isLinkLocal }
        var out: [(NetIface, NetIface)] = []
        for (i, a) in ok.enumerated() { for b in ok[(i + 1)...] {
            let m = a.mask & b.mask
            if (a.ip & m) == (b.ip & m) { out.append((a, b)) }
        } }
        return out
    }
    /// Aucune interface filaire, même mal réglée : seulement du Wi-Fi.
    var onlyWiFi: Bool { chosenIface.isEmpty && !interfaces.isEmpty && interfaces.allSatisfy(\.isWiFi) }

    /// Problèmes de la configuration saisie dans le formulaire.
    var formIssues: [AddressIssue] {
        let others = cameras.filter { $0.mac != selected }.map { (mac: $0.mac, ip: $0.ip) }
        let t = selectedCamera.flatMap(iface(of:))
        return checkAddress(ip: ip, mask: mask, gateway: gw, otherCameras: others,
                            macIP: t?.ip, macMask: t?.mask)
    }
    var formUnchanged: Bool {
        guard let c = selectedCamera else { return true }
        return c.ip == ip && c.mask == mask && c.gw == gw
    }
    var canApply: Bool {
        selectedCamera != nil && !busy && !formUnchanged && !formIssues.contains(where: { $0.isBlocking })
    }

    func fillForm() {
        guard let c = selectedCamera ?? selected.flatMap(camera) else { return }
        ip = c.ip; mask = c.mask; gw = c.gw
    }

    // MARK: Journal

    private func append(_ level: LogEntry.Level, _ s: String) {
        let e = LogEntry(date: Date(), level: level, text: s)
        DispatchQueue.main.async {
            self.log.append(e)
            if self.log.count > 300 { self.log.removeFirst(self.log.count - 300) }
        }
    }
    func info(_ s: String) { append(.info, s) }
    func success(_ s: String) { append(.success, s) }
    func warn(_ s: String) { append(.warning, s) }
    func error(_ s: String) { append(.error, s) }

    func copyLog() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(log.map(\.line).joined(separator: "\n"), forType: .string)
    }

    private func setActivity(_ s: String?) { DispatchQueue.main.async { self.activity = s } }
    private func setOp(_ mac: String, _ op: CameraOp?) { DispatchQueue.main.async { self.ops[mac] = op } }

    // MARK: Suggestion d'adresse

    /// Interface utilisable reliant la caméra sélectionnée (pour proposer une adresse).
    var selectedIface: NetIface? {
        guard let c = selectedCamera, let t = iface(of: c), t.prefix < 31 else { return nil }
        return t
    }

    func suggest() {
        if demo { return }
        guard let t = selectedIface else { return }
        let used = Set(cameras.compactMap { ipToUInt($0.ip) })
        setActivity(tr("Recherche d'une adresse libre dans \(t.cidrText)…", "Looking for a free address in \(t.cidrText)…"))
        DispatchQueue.global().async {
            defer { self.setActivity(nil) }
            guard let ip = nextFreeIP(iface: t, used: used) else {
                self.warn(tr("Aucune adresse libre trouvée dans \(t.cidrText).", "No free address found in \(t.cidrText)."))
                return
            }
            let gw = defaultGateway(in: t)
            DispatchQueue.main.async {
                self.ip = uintToIP(ip); self.mask = uintToIP(t.mask); self.gw = gw
            }
        }
    }

    // MARK: Changement d'IP (protocole inchangé, validé sur caméra réelle)

    /// Bloquant : à appeler hors du thread principal.
    func applySync(mac: String, ip: String, mask: String, gw: String) -> Bool {
        guard let cam = camera(mac) else { error(tr("Caméra \(mac) introuvable.", "Camera \(mac) not found.")); return false }
        guard let nip = ipBytes(ip), let nmask = ipBytes(mask), let ngw = ipBytes(gw) else {
            error(tr("Adresse, masque ou passerelle invalide.", "Invalid address, mask or gateway.")); return false
        }
        lock.lock(); let sock = sockets[cam.iface]; acks.remove(mac); lock.unlock()
        guard let s = sock else { error(tr("Interface \(cam.iface) indisponible.", "Interface \(cam.iface) unavailable.")); return false }
        let pcMac = s.iface.mac
        let pcIP = ipBytes(s.iface.ipText) ?? [0, 0, 0, 0]
        info("\(cam.displayName) \(mac) : \(cam.ip) → \(ip) (via \(cam.iface))")

        setOp(mac, .running(tr("Envoi de la configuration…", "Sending configuration…")))
        let setPkt = Proto.buildSet(cam: cam, pcMac: pcMac, pcIP: pcIP, newIP: nip, mask: nmask, gw: ngw)
        guard s.sendBroadcast(setPkt) else {
            let msg = tr("Envoi impossible sur \(cam.iface) (\(s.lastErrorText)). Vérifiez le masque de sous-réseau de cette interface dans Réglages Système › Réseau (255.255.255.0 par exemple).",
                         "Cannot send on \(cam.iface) (\(s.lastErrorText)). Check this interface's subnet mask in System Settings › Network (e.g. 255.255.255.0).")
            error("✘ " + msg)
            setOp(mac, .failed(tr("Envoi impossible", "Cannot send")))
            DispatchQueue.main.async { self.failAlert = msg }
            return false
        }
        for _ in 0..<2 { Thread.sleep(forTimeInterval: 0.1); s.sendBroadcast(setPkt) }
        Thread.sleep(forTimeInterval: 0.1)
        lock.lock(); let acked = acks.contains(mac); lock.unlock()
        if !acked { warn(tr("Pas d'accusé de réception de la caméra. Si elle est allumée depuis plus de 20 min, éteignez-la puis rallumez-la.", "No acknowledgement from the camera. If it has been powered on for more than 20 min, switch it off and on again.")) }

        setOp(mac, .running(tr("Validation…", "Applying…")))
        let applyPkt = Proto.buildApply(mac: mac, pcMac: pcMac, pcIP: pcIP)
        for _ in 0..<10 { s.sendBroadcast(applyPkt); Thread.sleep(forTimeInterval: 0.11) }
        Thread.sleep(forTimeInterval: 1.0)

        setOp(mac, .running(tr("Attente de la confirmation…", "Waiting for confirmation…")))
        for i in 0..<14 {
            if i % 4 == 0 { scan() }
            Thread.sleep(forTimeInterval: 0.5)
            if let c = camera(mac), c.ip == ip {
                success(tr("✔︎ \(cam.displayName) \(mac) est maintenant en \(ip)", "✔︎ \(cam.displayName) \(mac) is now at \(ip)"))
                setOp(mac, .success(ip))
                return true
            }
        }
        let reason = tr("Une caméra allumée depuis plus de 20 minutes ne peut plus être modifiée : éteignez-la, rallumez-la, puis réessayez dans les 20 minutes.",
                        "A camera powered on for more than 20 minutes can no longer be changed: switch it off and on again, then retry within 20 minutes.")
        error(tr("✘ Nouvelle IP non confirmée pour \(mac). ", "✘ New IP not confirmed for \(mac). ") + reason)
        setOp(mac, .failed(tr("Non confirmé", "Not confirmed")))
        DispatchQueue.main.async {
            self.failAlert = tr("La caméra \(cam.displayName) (\(mac)) n'a pas pris l'adresse \(ip).\n\n", "Camera \(cam.displayName) (\(mac)) did not take address \(ip).\n\n") + reason
        }
        return false
    }

    func apply() {
        if demo { return }
        guard let c = selectedCamera else { return }
        let (mac, ip, mask, gw) = (c.mac, self.ip, self.mask, self.gw)
        busy = true
        activity = tr("Changement d'adresse de \(c.displayName)…", "Changing address of \(c.displayName)…")
        DispatchQueue.global().async {
            _ = self.applySync(mac: mac, ip: ip, mask: mask, gw: gw)
            DispatchQueue.main.async { self.busy = false; self.activity = nil }
        }
    }

    /// Met chaque caméra hors réseau dans le réseau de l'interface du Mac qui la relie.
    func autoAssign(only: Set<String>? = nil) {
        if demo { return }
        let todo = cameras.filter { !isCompatible($0) && (only?.contains($0.mac) ?? true) }.sorted { $0.mac < $1.mac }
        if todo.isEmpty { info(tr("Toutes les caméras sont déjà dans le réseau du Mac.", "All cameras are already in the Mac's network.")); return }
        let ifaces = Dictionary(uniqueKeysWithValues: interfaces.map { ($0.name, $0) })
        var used = Set(cameras.compactMap { ipToUInt($0.ip) })
        busy = true
        DispatchQueue.global().async {
            var done = 0
            for (n, c) in todo.enumerated() {
                self.setActivity(tr("Caméra \(n + 1) sur \(todo.count) : \(c.displayName)…", "Camera \(n + 1) of \(todo.count): \(c.displayName)…"))
                guard let t = ifaces[c.iface], t.prefix < 31 else {
                    self.error(tr("\(c.displayName) : l'interface \(c.iface) ne permet pas d'envoyer (masque de sous-réseau à corriger).",
                                  "\(c.displayName): interface \(c.iface) cannot send (subnet mask needs fixing)."))
                    self.setOp(c.mac, .failed(tr("Interface inutilisable", "Unusable interface")))
                    continue
                }
                guard let ip = nextFreeIP(iface: t, used: used) else {
                    self.error(tr("Plus d'adresse libre dans \(t.cidrText).", "No free address left in \(t.cidrText).")); continue
                }
                used.insert(ip)
                if self.applySync(mac: c.mac, ip: uintToIP(ip), mask: uintToIP(t.mask), gw: defaultGateway(in: t)) { done += 1 }
            }
            self.info(tr("Terminé : \(done) sur \(todo.count) caméra(s) déplacée(s).", "Done: \(done) of \(todo.count) camera(s) moved."))
            DispatchQueue.main.async { self.busy = false; self.activity = nil; self.fillForm() }
        }
    }

    // MARK: Actions diverses

    func openWeb(_ c: Camera) {
        if let u = URL(string: "http://\(c.ip)") { NSWorkspace.shared.open(u) }
    }

    func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
}
