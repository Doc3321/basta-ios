import EponaKit
import PhotosUI
import SwiftUI
import UIKit

/// "המראה של האפליקציה" (`BrandingEditor.tsx`): the business's name, the client app's names,
/// language and look, two colours with the API's live contrast check (saving waits for a
/// readable pair), the display font, the logo, and a small preview. `settings:manage`.
struct BrandingScreen: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        BrandingHost(api: app.api, businessName: app.session.business?.name ?? "")
    }
}

private struct BrandingHost: View {
    @State private var model: BrandingModel

    init(api: APIClient, businessName: String) {
        _model = State(initialValue: BrandingModel(api: api, businessName: businessName))
    }

    var body: some View { BrandingView(model: model) }
}

private struct BrandingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @Bindable var model: BrandingModel
    @State private var logoPick: PhotosPickerItem?
    @State private var confirmRemoveLogo = false

    var body: some View {
        Form {
            if let notice = model.notice {
                PresenceNotice(text: Self.text(notice)) { model.notice = nil }
                    .id(notice)
            }
            if let problem = model.problem {
                AuthProblemBanner(error: problem) { Task { await model.load() } }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            if model.branding != nil {
                businessSection
                appSection
                colorsSection
                logoSection
                previewSection
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .navigationTitle(Text("settings.branding.title"))
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if model.branding == nil && model.problem == nil { ProgressView() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.branding != nil {
                SettingsSaveBar(busy: model.saving, enabled: model.dirty && !model.blocked, title: "settings.branding.save") {
                    Task { await model.save() }
                }
            }
        }
        .task(id: "\(model.primary)|\(model.accent)") {
            model.colorsChanged()
            guard model.checking else { return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await model.checkContrast()
        }
        .onChange(of: logoPick) { _, item in
            guard let item else { return }
            Task { await upload(item) }
        }
        .confirmationDialog(Text("settings.branding.logoRemoveTitle"), isPresented: $confirmRemoveLogo, titleVisibility: .visible) {
            Button("settings.branding.logoRemove", role: .destructive) { Task { await model.removeLogo() } }
            Button("action.cancel", role: .cancel) {}
        }
        .sensoryFeedback(.success, trigger: model.notice) { _, new in new != nil }
        .refreshable { await model.load() }
        .task { if model.branding == nil { await model.load() } }
    }

    private static func text(_ notice: BrandingModel.Notice) -> Text {
        switch notice {
        case .saved: Text("settings.branding.saved")
        case .businessSaved: Text("settings.branding.businessSaved")
        case .logoUploaded: Text("settings.branding.logoUploaded")
        }
    }

    // MARK: the business's name

    private var businessSection: some View {
        Section {
            TextField("settings.branding.businessName", text: $model.businessName)
                .textContentType(.organizationName)
            Button {
                Task {
                    if await model.saveBusiness() { await app.didChangeBusiness() }
                }
            } label: {
                HStack(spacing: Space.s2) {
                    if model.businessBusy { ProgressView() }
                    Text("action.save")
                }
            }
            .disabled(!model.businessDirty || model.businessBusy)
        } header: {
            Text("settings.branding.business")
        }
    }

    // MARK: the client app's names, language, look

    private var appSection: some View {
        Section {
            VStack(alignment: .leading, spacing: Space.s1) {
                TextField("settings.branding.appName", text: $model.appName)
                    .onChange(of: model.appName) { _, v in if v.count > 60 { model.appName = String(v.prefix(60)) } }
                Text("settings.branding.appNameHint").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
            VStack(alignment: .leading, spacing: Space.s1) {
                TextField("settings.branding.shortName", text: $model.shortName)
                    .onChange(of: model.shortName) { _, v in if v.count > 12 { model.shortName = String(v.prefix(12)) } }
                Text("settings.branding.shortNameHint").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
            VStack(alignment: .leading, spacing: Space.s1) {
                TextField("settings.branding.assistantName", text: $model.assistantName)
                    .onChange(of: model.assistantName) { _, v in if v.count > 60 { model.assistantName = String(v.prefix(60)) } }
                Text("settings.branding.assistantNameHint \(model.businessName)").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
            Picker("settings.branding.locale", selection: $model.locale) {
                Text("settings.branding.localeHe").tag("he")
                Text("settings.branding.localeEn").tag("en")
            }
            Picker("settings.branding.theme", selection: $model.theme) {
                Text("settings.branding.themeSystem").tag("system")
                Text("settings.branding.themeLight").tag("light")
                Text("settings.branding.themeDark").tag("dark")
            }
        } header: {
            Text("settings.branding.app")
        } footer: {
            Text("settings.branding.themeHint")
        }
    }

    // MARK: colours and font

    private var colorsSection: some View {
        Section {
            BrandColorRow(
                title: "settings.branding.primary", hint: "settings.branding.primaryHint",
                hex: $model.primary, ratio: model.contrast?.primaryRatio, minimum: BrandHex.primaryMin,
                checking: model.checking)
            BrandColorRow(
                title: "settings.branding.accent", hint: "settings.branding.accentHint",
                hex: $model.accent, ratio: model.contrast?.accentRatio, minimum: BrandHex.accentMin,
                checking: model.checking)
            Picker("settings.branding.font", selection: $model.font) {
                Text("settings.branding.fontFredoka").tag("fredoka")
                Text("settings.branding.fontAssistant").tag("assistant")
                Text("settings.branding.fontSystem").tag("system")
            }
            if let contrast = model.contrast, !contrast.ok, !model.checking {
                Label("settings.branding.contrastBlocked", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(BrandColor.danger)
            }
        } header: {
            Text("settings.branding.colors")
        } footer: {
            Text("settings.branding.fontHint")
        }
    }

    // MARK: logo

    private var logoSection: some View {
        Section {
            HStack(spacing: Space.s3) {
                if let path = model.logoPath {
                    RemoteImage(path: path, size: 56)
                        .accessibilityLabel(Text("settings.branding.logoAlt"))
                } else {
                    Text("settings.branding.noLogo")
                        .font(.subheadline)
                        .foregroundStyle(BrandColor.inkMuted)
                }
                Spacer(minLength: 0)
                if model.logoBusy { ProgressView() }
            }
            PhotosPicker(selection: $logoPick, matching: .images) {
                Label(model.logoPath == nil ? LocalizedStringKey("settings.branding.logoChoose") : LocalizedStringKey("settings.branding.logoReplace"),
                      systemImage: "photo.on.rectangle")
            }
            .disabled(model.logoBusy)
            if model.branding?.hasLogo == true {
                Button("settings.branding.logoRemove", systemImage: "trash", role: .destructive) {
                    confirmRemoveLogo = true
                }
                .disabled(model.logoBusy)
            }
            if let problem = model.logoProblem {
                AuthProblemBanner(error: problem)
            }
        } header: {
            Text("settings.branding.logo")
        } footer: {
            Text("settings.branding.logoHint")
        }
    }

    /// The picked image as PNG when it has transparency is impossible to tell here; JPEG keeps
    /// it small and the API makes the icons from it (opaque on iOS anyway).
    private func upload(_ item: PhotosPickerItem) async {
        defer { logoPick = nil }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let jpeg = PhotoEncoding.jpeg(image, maxSide: 1024)
        else { return }
        await model.uploadLogo(jpeg)
    }

    // MARK: preview

    private var previewSection: some View {
        Section {
            BrandPreview(
                appName: model.appName, primary: model.primaryHex, accent: model.accentHex,
                primaryText: model.checking ? nil : model.contrast?.primaryText,
                logoPath: model.logoPath)
            if let url = model.branding.flatMap({ URL(string: $0.appUrl) }) {
                Button("settings.branding.openApp", systemImage: "arrow.up.forward.app") { openURL(url) }
            }
        } header: {
            Text("settings.branding.preview")
        }
    }
}

/// One colour: the system colour picker, the hex value and the API's ratio.
private struct BrandColorRow: View {
    let title: LocalizedStringKey
    let hint: LocalizedStringKey
    @Binding var hex: String
    let ratio: Double?
    let minimum: Double
    let checking: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s3) {
                ColorPicker(selection: colorBinding, supportsOpacity: false) {
                    Text(title).foregroundStyle(BrandColor.ink)
                }
                TextField(text: $hex, prompt: Text(verbatim: "#RRGGBB")) { Text("settings.branding.hex") }
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .environment(\.layoutDirection, .leftToRight)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 110)
                    .onChange(of: hex) { _, v in if v.count > 7 { hex = String(v.prefix(7)) } }
                    .accessibilityLabel(Text("settings.branding.hex"))
            }
            if BrandHex.normalize(hex) == nil {
                Text("settings.branding.invalidColor").font(.footnote).foregroundStyle(BrandColor.danger)
            } else if checking {
                Text("settings.branding.checking").font(.footnote).foregroundStyle(BrandColor.inkMuted)
            } else if let ratio {
                ratioLabel(ratio)
            }
            Text(hint).font(.footnote).foregroundStyle(BrandColor.inkMuted)
        }
    }

    private func ratioLabel(_ ratio: Double) -> some View {
        let value = String(format: "%.1f", ratio)
        let ok = ratio >= minimum
        return Label {
            ok ? Text("settings.branding.contrastOk \(Bidi.ltr(value))") : Text("settings.branding.contrastLow \(Bidi.ltr(value))")
        } icon: {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(ok ? BrandColor.success : BrandColor.danger)
    }

    private var colorBinding: Binding<Color> {
        Binding(
            get: { BrandSwatch.color(hex) ?? BrandColor.meadow },
            set: { color in
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) else { return }
                hex = BrandHex.string(red: Double(r), green: Double(g), blue: Double(b))
            })
    }
}

/// The business's own colours (validated `#RRGGBB`) for the editor's swatches and preview.
enum BrandSwatch {
    static func color(_ hex: String?) -> Color? {
        guard let hex, let c = BrandHex.components(hex) else { return nil }
        return Color(red: c.0, green: c.1, blue: c.2)
    }
}

/// A small picture of the client app with the chosen name, logo and colours.
private struct BrandPreview: View {
    let appName: String
    let primary: String?
    let accent: String?
    let primaryText: String?
    let logoPath: String?

    var body: some View {
        let fill = BrandSwatch.color(primary) ?? BrandColor.meadow
        let onFill = BrandSwatch.color(primaryText) ?? BrandColor.onMeadow
        let second = BrandSwatch.color(accent) ?? BrandColor.gallop
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(spacing: Space.s2) {
                if let logoPath {
                    RemoteImage(path: logoPath, size: 32)
                } else {
                    RoundedRectangle(cornerRadius: 8).fill(fill).frame(width: 32, height: 32)
                }
                Text(verbatim: appName.isEmpty ? " " : appName)
                    .font(.headline)
                    .foregroundStyle(BrandColor.ink)
                    .lineLimit(1)
            }
            Capsule().fill(second).frame(width: 120, height: 8)
                .accessibilityHidden(true)
            Text("settings.branding.previewButton")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(onFill)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(fill, in: .rect(cornerRadius: Radius.md))
        }
        .padding(Space.s4)
        .background(BrandColor.surfaceSunken, in: .rect(cornerRadius: Radius.lg))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("settings.branding.previewLabel"))
    }
}
