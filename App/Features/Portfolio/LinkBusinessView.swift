import EponaKit
import SwiftUI

/// "התחבר לעסק קיים" (the web's `LinkBusinessForm.tsx`): the email or phone and password of the
/// account that owns the other business, then that account's second factor. Its businesses join
/// this account as an owner and the business switcher moves between them. Opening a new business
/// is not offered in the app (App Store 3.1.1).
struct LinkBusinessScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: LinkBusinessModel?

    var body: some View {
        Group {
            if let model { LinkBusinessView(model: model) } else { ProgressView() }
        }
        .navigationTitle(Text("portfolio.link.title"))
        .navigationBarTitleDisplayMode(.inline)
        .task { if model == nil { model = LinkBusinessModel(api: app.api) } }
    }
}

struct LinkBusinessView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: LinkBusinessModel
    @FocusState private var focus: Field?

    enum Field: Hashable { case login, password, code }

    var body: some View {
        Form {
            if let linked = model.linked {
                Section {
                    NoticeBannerText(text: Text("portfolio.link.done \(linked.joined(separator: ", "))"))
                        .listRowBackground(Color.clear)
                    Button {
                        dismiss()
                    } label: {
                        Text("portfolio.link.close").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glassProminent)
                    .listRowBackground(Color.clear)
                }
            } else if let step = model.step {
                codeStep(step)
            } else {
                loginStep
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .sensoryFeedback(.success, trigger: model.linked)
        .sensoryFeedback(.error, trigger: model.problem != nil) { _, new in new }
    }

    private var loginStep: some View {
        Section {
            Text("portfolio.link.body").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
            TextField("portfolio.link.login", text: $model.login)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .environment(\.layoutDirection, .leftToRight)
                .multilineTextAlignment(AppLocale.current.isRTL ? .trailing : .leading)
                .focused($focus, equals: .login)
                .submitLabel(.next)
                .onSubmit { focus = .password }
            SecureField("portfolio.link.password", text: $model.password)
                .textContentType(.password)
                .focused($focus, equals: .password)
                .submitLabel(.continue)
                .onSubmit { Task { await model.start() } }
            if let problem = model.problem { problemView(problem) }
            Button {
                Task { await model.start() }
            } label: {
                label("portfolio.link.next")
            }
            .buttonStyle(.glassProminent)
            .disabled(!model.canStart)
            .listRowBackground(Color.clear)
        } footer: {
            Text("portfolio.link.noNew")
        }
    }

    private func codeStep(_ step: LinkBusinessStartOut) -> some View {
        Section {
            if let hint = step.phoneHint {
                Text("portfolio.link.codeSms \(hint)").font(.subheadline)
            } else {
                Text("portfolio.link.codeApp").font(.subheadline)
            }
            TextField("portfolio.link.code", text: $model.code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .environment(\.layoutDirection, .leftToRight)
                .multilineTextAlignment(AppLocale.current.isRTL ? .trailing : .leading)
                .monospacedDigit()
                .focused($focus, equals: .code)
                .onAppear { focus = .code }
            if let problem = model.problem { problemView(problem) }
            Button {
                Task {
                    if await model.finish() != nil {
                        // The new businesses appear in the switcher at once.
                        await app.start()
                        await app.scope?.portfolio.load()
                    }
                }
            } label: {
                label("portfolio.link.submit")
            }
            .buttonStyle(.glassProminent)
            .disabled(!model.canFinish)
            .listRowBackground(Color.clear)
            Button("portfolio.link.back") { model.back() }
                .disabled(model.busy)
        }
    }

    @ViewBuilder
    private func problemView(_ problem: APIError) -> some View {
        if let copy = Self.copy(problem) {
            Label {
                Text(copy)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            .font(.subheadline)
            .foregroundStyle(BrandColor.danger)
        } else {
            ProblemBanner(error: problem)
        }
    }

    /// The link's own refusals in plain words; anything else through `ProblemBanner`.
    static func copy(_ problem: APIError) -> LocalizedStringResource? {
        switch problem.problem?.key {
        case "link-same-account": return "portfolio.link.sameAccount"
        case "link-needs-2fa": return "portfolio.link.needs2fa"
        case "link-no-business": return "portfolio.link.noBusiness"
        case "link-expired": return "portfolio.link.expired"
        default: return nil
        }
    }

    private func label(_ title: LocalizedStringKey) -> some View {
        Group {
            if model.busy { ProgressView() } else { Text(title) }
        }
        .frame(maxWidth: .infinity, minHeight: 44)
    }
}
