import SwiftUI
import EasyIPCore

/// Colonne de droite : fiche de la caméra sélectionnée et formulaire de nouvelle adresse.
struct DetailPanel: View {
    @EnvironmentObject var m: Model
    @State private var askApply = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let c = m.selectedCamera {
                    CameraCard(camera: c)
                    addressForm(c)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "video.badge.ellipsis").font(.system(size: 34)).foregroundColor(Brand.accent)
                        Text(tr("Sélectionnez une caméra", "Select a camera")).font(.headline)
                        Text(tr("pour voir sa fiche et changer son adresse IP.", "to see its details and change its IP address."))
                            .font(.callout).foregroundColor(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                }
                Callout(systemImage: "timer", color: Brand.yellow,
                        text: tr("Une caméra n'accepte un changement d'adresse IP que pendant les 20 minutes qui suivent sa mise sous tension. Passé ce délai, éteignez-la puis rallumez-la.",
                                 "A camera only accepts an IP address change during the first 20 minutes after power-on. After that, switch it off and on again."),
                        iconColor: Brand.orange)
            }
            .padding(14)
        }
        .alert(tr("Appliquer cette adresse ?", "Apply this address?"), isPresented: $askApply) {
            Button(tr("Appliquer", "Apply")) { m.apply() }
            Button(tr("Annuler", "Cancel"), role: .cancel) {}
        } message: {
            let name = m.selectedCamera?.displayName ?? ""
            Text(tr("\(name) (\(m.selected ?? "")) passera en \(m.ip), masque \(m.mask), passerelle \(m.gw).",
                    "\(name) (\(m.selected ?? "")) will be set to \(m.ip), mask \(m.mask), gateway \(m.gw)."))
        }
    }

    @ViewBuilder
    func addressForm(_ c: Camera) -> some View {
        let issues = m.formIssues
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Nouvelle adresse", "New address")).font(.headline)
            AddressField(label: tr("Adresse IP", "IP address"), text: $m.ip,
                         bad: issues.contains(.invalidIP) || issues.contains(.networkOrBroadcast) || issues.contains(where: { if case .usedByOtherCamera = $0 { return true }; return false }) || issues.contains(.sameAsMac))
            AddressField(label: tr("Masque", "Subnet mask"), text: $m.mask, bad: issues.contains(.invalidMask))
            AddressField(label: tr("Passerelle", "Gateway"), text: $m.gw,
                         bad: issues.contains(.invalidGateway) || issues.contains(.gatewayOutsideSubnet) || issues.contains(.sameAsGateway))

            ForEach(Array(issues.enumerated()), id: \.offset) { _, issue in
                Label(issue.message, systemImage: issue.isBlocking ? "xmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundColor(issue.isBlocking ? Brand.error : Brand.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button { m.suggest() } label: { Label(tr("Proposer une IP libre", "Suggest a free IP"), systemImage: "wand.and.stars") }
                    .disabled(m.selectedIface == nil || m.busy)
                    .help(tr("Choisit une adresse libre dans le réseau du Mac (vérifiée par ping) et reprend sa passerelle.",
                             "Picks a free address in the Mac's network (checked by ping) and uses its gateway."))
                Button(tr("Rétablir", "Reset")) { m.fillForm() }
                    .disabled(m.formUnchanged)
                Spacer()
            }
            .controlSize(.small)

            Button { askApply = true } label: {
                HStack {
                    Spacer()
                    if case .running(let step)? = m.ops[c.mac] {
                        ProgressView().controlSize(.small).scaleEffect(0.7)
                        Text(step)
                    } else {
                        Image(systemName: "arrow.right.circle.fill")
                        Text(tr("Appliquer à la caméra", "Apply to camera"))
                    }
                    Spacer()
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(Brand.accent)
            .controlSize(.large)
            .disabled(!m.canApply)
            .keyboardShortcut(.defaultAction)

            switch m.ops[c.mac] {
            case .success(let ip)?:
                Label(tr("Adresse \(ip) confirmée par la caméra.", "Address \(ip) confirmed by the camera."), systemImage: "checkmark.seal.fill")
                    .font(.callout).foregroundColor(Brand.ok)
            case .failed?:
                Label(tr("Changement non confirmé : redémarrez la caméra et réessayez.", "Change not confirmed: restart the camera and retry."), systemImage: "xmark.octagon.fill")
                    .font(.callout).foregroundColor(Brand.error)
            default:
                EmptyView()
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.2)))
    }
}

struct AddressField: View {
    let label: String
    @Binding var text: String
    let bad: Bool

    var body: some View {
        HStack {
            Text(label).frame(width: 90, alignment: .leading).foregroundColor(.secondary)
            TextField("0.0.0.0", text: $text)
                .textFieldStyle(.roundedBorder)
                .font(.body.monospacedDigit())
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(bad ? Brand.error : .clear, lineWidth: 1.5))
        }
    }
}

struct CameraCard: View {
    @EnvironmentObject var m: Model
    let camera: Camera

    var body: some View {
        let c = camera
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Image(systemName: "video.fill")
                    .font(.title2).foregroundColor(.white)
                    .frame(width: 42, height: 42)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Brand.red))
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.displayName).font(.title3.weight(.semibold))
                    if !c.title.isEmpty && c.title != c.displayName {
                        Text(c.title).foregroundColor(.secondary)
                    }
                }
                Spacer()
            }
            if m.isCompatible(c) {
                StatusBadge(text: tr("Dans le réseau de \(c.iface)", "In \(c.iface)'s network"), systemImage: "checkmark.circle.fill", color: Brand.ok)
            } else {
                StatusBadge(text: tr("Hors du réseau de \(c.iface)", "Outside \(c.iface)'s network"), systemImage: "exclamationmark.triangle.fill", color: Brand.warning)
            }
            VStack(spacing: 6) {
                InfoRow(label: tr("Adresse IP", "IP address"), value: c.ip, copy: { m.copy(c.ip) })
                InfoRow(label: tr("Masque", "Mask"), value: c.mask)
                InfoRow(label: tr("Passerelle", "Gateway"), value: c.gw)
                InfoRow(label: "MAC", value: c.mac, copy: { m.copy(c.mac) })
                InfoRow(label: tr("Reliée par", "Connected via"),
                        value: m.iface(of: c).map { "\($0.displayName) (\($0.name)), \($0.cidrText)" } ?? c.iface)
                InfoRow(label: tr("Dernier signal", "Last seen"), value: relativeAge(c.lastSeen, now: m.now))
            }
            Button { m.openWeb(c) } label: {
                Label(tr("Ouvrir l'interface web", "Open web interface"), systemImage: "safari")
            }
            .disabled(!m.isCompatible(c))
            .help(m.isCompatible(c) ? "http://\(c.ip)"
                  : tr("Mettez d'abord la caméra dans le réseau du Mac.", "Move the camera into the Mac's network first."))
        }
    }
}

struct InfoRow: View {
    let label: String
    let value: String
    var copy: (() -> Void)? = nil

    var body: some View {
        HStack {
            Text(label).foregroundColor(.secondary).frame(width: 110, alignment: .leading)
            Text(value.isEmpty ? "—" : value).font(.body.monospacedDigit()).textSelection(.enabled)
            Spacer()
            if let copy = copy {
                Button(action: copy) { Image(systemName: "doc.on.doc") }
                    .buttonStyle(.borderless)
                    .help(tr("Copier", "Copy"))
            }
        }
        .font(.callout)
    }
}
