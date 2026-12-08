import SwiftUI
import UniformTypeIdentifiers

struct WrapLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 320
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: size.width, height: size.height))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct MemoriaScreen<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    let eyebrow: String
    let title: String
    var onBack: (() -> Void)?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(eyebrow: eyebrow, title: title, onBack: onBack)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    content()
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .frame(maxWidth: 740)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { WarmBackground() }
        .foregroundStyle(MemoriaTheme.ink(scheme))
    }
}

struct ScreenHeader: View {
    @Environment(\.colorScheme) private var scheme
    let eyebrow: String
    let title: String
    var onBack: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let onBack {
                Button(action: onBack) {
                    Label("Retour", systemImage: "chevron.left")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(MemoriaTheme.accentText(scheme))
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.plain)
                .padding(.bottom, 4)
            }
            Text(eyebrow)
                .font(.system(size: 13, weight: .bold))
                .tracking(1.5)
                .textCase(.uppercase)
                .foregroundStyle(MemoriaTheme.accentText(scheme))
            Text(title)
                .font(.system(size: 28, weight: .semibold, design: .serif))
                .foregroundStyle(MemoriaTheme.ink(scheme))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 18)
        .padding(.trailing, 124)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }
}

struct MBCMenu: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Menu {
            Button {
                app.open(.account)
            } label: {
                if app.session == nil {
                    Text("Se connecter")
                } else {
                    MemberName(name: "Mon compte", verified: app.profile?.isVerified == true)
                }
            }
            ShareLink(
                item: URL(string: "https://manobofficiel.github.io/MEMOR-IA/")!,
                subject: Text("MEMOR'IA"),
                message: Text("Découvre MEMOR'IA")
            ) {
                Text("Partager l'application")
            }
        } label: {
            Text("MBC")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(MemoriaTheme.accentInk(scheme))
                .frame(width: 52, height: 52)
                .background(MemoriaTheme.accent(scheme), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("MBC, compte et partage")
    }
}

struct Card<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    var centered = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: centered ? .center : .leading, spacing: 12) {
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
        .background(MemoriaTheme.card(scheme), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(MemoriaTheme.line(scheme), lineWidth: 1)
        )
        .shadow(color: .black.opacity(scheme == .dark ? 0.35 : 0.08), radius: 16, y: 8)
    }
}

enum MemoriaButtonKind {
    case primary, secondary, ghost, danger
}

struct MemoriaButton: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    var kind: MemoriaButtonKind = .primary
    var fills = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.bold))
                .multilineTextAlignment(.center)
                .foregroundStyle(foreground)
                .padding(.horizontal, 16)
                .frame(maxWidth: fills ? .infinity : nil)
                .frame(minHeight: 48)
                .background {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(fill)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(border, lineWidth: kind == .secondary ? 1 : 0)
                }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.55)
    }

    private var foreground: Color {
        switch kind {
        case .primary: MemoriaTheme.accentInk(scheme)
        case .secondary: MemoriaTheme.ink(scheme)
        case .ghost: MemoriaTheme.accentText(scheme)
        case .danger: MemoriaTheme.danger(scheme)
        }
    }

    private var fill: Color {
        switch kind {
        case .primary: MemoriaTheme.accent(scheme)
        case .secondary, .ghost: .clear
        case .danger: MemoriaTheme.dangerSoft(scheme)
        }
    }

    private var border: Color {
        kind == .secondary ? MemoriaTheme.lineStrong(scheme) : .clear
    }
}

struct InputChrome: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(MemoriaTheme.field(scheme), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(MemoriaTheme.lineStrong(scheme), lineWidth: 1)
            )
    }
}

extension View {
    func inputChrome() -> some View {
        modifier(InputChrome())
    }
}

struct MemoriaEditor: View {
    @Binding var text: String
    var axisMin: CGFloat = 120

    var body: some View {
        TextEditor(text: $text)
            .frame(minHeight: axisMin)
            .scrollContentBackground(.hidden)
            .inputChrome()
    }
}

struct FormErrorText: View {
    @Environment(\.colorScheme) private var scheme
    let message: String

    var body: some View {
        Text(message)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(MemoriaTheme.danger(scheme))
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(message)
    }
}

struct EmptyMark: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Image(systemName: "heart.fill")
            .font(.system(size: 28))
            .foregroundStyle(MemoriaTheme.accentText(scheme))
            .frame(width: 64, height: 64)
            .background(MemoriaTheme.soft(scheme), in: Circle())
            .accessibilityHidden(true)
    }
}

struct SectionHeading: View {
    let title: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .center) {
            Text(title)
                .font(.system(size: 22, weight: .semibold, design: .serif))
            Spacer(minLength: 8)
            if let actionTitle, let action {
                MemoriaButton(title: actionTitle, kind: actionTitle == "Ajouter" ? .primary : .secondary, action: action)
            }
        }
    }
}

struct PersonAvatar: View {
    @Environment(\.colorScheme) private var scheme
    let name: String
    let filename: String?
    var size: CGFloat = 56

    var body: some View {
        Group {
            if let image = Self.image(filename) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Text(French.initial(name))
                    .font(.system(size: size * 0.42, weight: .semibold, design: .serif))
                    .foregroundStyle(MemoriaTheme.accentText(scheme))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(MemoriaTheme.soft(scheme))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    static func image(_ filename: String?) -> UIImage? {
        guard let url = MediaStore.fileURL(filename) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}

struct CrisisResources: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL

    var body: some View {
        Card {
            Text("Si tu as besoin d'une personne")
                .font(.system(size: 22, weight: .semibold, design: .serif))
            Text("IA MEMORIA n'est pas un thérapeute et ne remplace pas une aide humaine.")
                .font(.subheadline)
                .foregroundStyle(MemoriaTheme.muted(scheme))
            crisisLink(number: "3114", detail: "Prévention du suicide · 24h/24 · gratuit", url: "tel:3114")
            crisisLink(number: "112", detail: "Urgence", url: "tel:112")
        }
    }

    private func crisisLink(number: String, detail: String, url: String) -> some View {
        Button {
            guard let destination = URL(string: url) else { return }
            if ProcessInfo.processInfo.isiOSAppOnMac {
                app.showToast("Sur Mac, appelle le \(number) depuis ton téléphone. \(detail)")
                return
            }
            openURL(destination)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(number).font(.title3.weight(.bold))
                    Text(detail).font(.subheadline)
                }
                Spacer()
                Text("Appeler").font(.body.weight(.bold))
            }
            .foregroundStyle(MemoriaTheme.ink(scheme))
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(MemoriaTheme.soft(scheme), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Appeler le \(number). \(detail)")
    }
}

struct ClosedNote: View {
    let kind: String
    let status: ConfigStatus

    var body: some View {
        Card(centered: true) {
            EmptyMark()
            Text(title)
                .font(.system(size: 22, weight: .semibold, design: .serif))
                .multilineTextAlignment(.center)
            Text(message)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
    }

    private var title: String {
        switch status {
        case .serviceRole: "Clé incorrecte"
        case .invalid: "Configuration incomplète"
        case .empty, .ok:
            switch kind {
            case "forum": "Le forum partagé arrive bientôt"
            case "share": "Les témoignages partagés arrivent bientôt"
            case "account": "Les comptes arrivent bientôt"
            default: "IA MEMORIA arrive bientôt"
            }
        }
    }

    private var message: String {
        switch status {
        case .serviceRole:
            "La clé du serveur est une clé secrète. Il faut la clé publique anon, jamais une clé secrète ni la clé de l'IA."
        case .invalid:
            "L'adresse ou la clé du serveur n'est pas utilisable. Cette partie reste fermée en attendant."
        case .empty, .ok:
            switch kind {
            case "forum":
                "Les messages entre membres seront ouverts quand le serveur sera connecté. Ils sont prévus pour rester, sans date de fin. En attendant, le livre d'or de chaque proche reste sur cet appareil."
            case "share":
                "Quand le serveur sera prêt, un récit pourra être partagé. Il restera sans date de fin, sauf si tu le retires ou si un modérateur le retire. Ici, tes témoignages restent sur cet appareil."
            case "account":
                "La création de compte sera ajoutée avec le serveur en ligne. Tes proches, tes souvenirs et le livre d'or restent enregistrés sur cet appareil."
            default:
                "Cette présence douce sera là quand le serveur sera connecté. Tes souvenirs, eux, sont déjà sur cet appareil."
            }
        }
    }
}

struct ServerProblemCard: View {
    let retry: () -> Void

    var body: some View {
        Card {
            Text("Le serveur ne répond pas")
                .font(.system(size: 22, weight: .semibold, design: .serif))
            Text("Vérifie ta connexion et la configuration. Tes proches et tes souvenirs restent sur cet appareil.")
            MemoriaButton(title: "Réessayer", kind: .secondary, action: retry)
        }
    }
}

struct LoginPrompt: View {
    let fromChat: Bool
    let openAccount: () -> Void

    var body: some View {
        Card {
            Text(fromChat ? "Connecte-toi pour parler" : "Un forum entre membres")
                .font(.system(size: 22, weight: .semibold, design: .serif))
            Text(fromChat
                ? "IA MEMORIA est réservée aux comptes connectés, pour que le service reste protégé."
                : "Le forum est partagé entre les membres, avec des règles, le signalement et le blocage.")
            MemoriaButton(title: "Aller au compte", action: openAccount)
        }
    }
}

struct OptionalDateField: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    @Binding var iso: String?
    var maximum: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.body.weight(.bold))
            if let iso, let date = French.date(fromISODay: iso) {
                DatePicker(
                    title,
                    selection: Binding(
                        get: { date },
                        set: { self.iso = French.isoDay($0) }
                    ),
                    in: French.earliestDay ... (maximum ?? Date.distantFuture),
                    displayedComponents: .date
                )
                .labelsHidden()
                .environment(\.locale, French.locale)
                MemoriaButton(title: "Retirer la date", kind: .ghost) { self.iso = nil }
            } else {
                MemoriaButton(title: "Ajouter une date", kind: .secondary) {
                    let today = French.todayISO()
                    if let maximum, let todayDate = French.date(fromISODay: today), todayDate > maximum {
                        self.iso = French.isoDay(maximum)
                    } else {
                        self.iso = today
                    }
                }
            }
        }
        .foregroundStyle(MemoriaTheme.ink(scheme))
    }
}

struct PhotoViewer: View {
    @Environment(\.colorScheme) private var scheme
    let image: UIImage
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.92).ignoresSafeArea()
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .padding(16)
                .accessibilityLabel("Photo")
            VStack {
                HStack {
                    Spacer()
                    MemoriaButton(title: "Fermer", kind: .secondary, action: onClose)
                }
                Spacer()
            }
            .padding(16)
        }
    }
}

struct SafeImageButton: View {
    var title: String = "Importer une image"
    var allowMultiple = false
    var onData: ([Data]) -> Void
    @State private var show = false

    var body: some View {
        MemoriaButton(title: title, kind: .secondary) { show = true }
            .fileImporter(isPresented: $show, allowedContentTypes: [.image], allowsMultipleSelection: allowMultiple) { result in
                switch result {
                case .success(let urls):
                    let files = urls.compactMap { MediaStore.readSecurityScoped($0) }
                    if !files.isEmpty { onData(files) }
                case .failure:
                    break
                }
            }
    }
}

struct ConfirmStep: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let confirm: String
    let danger: Bool
    let perform: () -> Void
}
