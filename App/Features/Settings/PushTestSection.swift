import EponaKit
import SwiftUI

/// "שלח התראת בדיקה": with notifications allowed, sends one through the server and says honestly
/// whether a device took it (the web's `DevicePush`). A device the server doesn't know is
/// registered again once first.
struct PushTestSection: View {
    @Environment(AppModel.self) private var app
    @State private var model: PushTestModel?

    var body: some View {
        Section {
            Button {
                guard let model else { return }
                Task {
                    await model.send { await app.push.refreshIfAuthorized() }
                }
            } label: {
                HStack(spacing: Space.s2) {
                    if model?.busy == true { ProgressView().controlSize(.small) } else { Image(systemName: "bell.and.waves.left.and.right") }
                    Text("settings.pushTest")
                }
            }
            .disabled(model?.busy ?? true)
            if let result = model?.result {
                resultText(result)
                    .font(.footnote)
            }
        }
        .task { if model == nil { model = PushTestModel(api: app.api) } }
        .sensoryFeedback(trigger: model?.result) { _, new in
            switch new {
            case .some(.sent): .success
            case .some: .error
            case .none: nil
            }
        }
    }

    @ViewBuilder
    private func resultText(_ result: PushTestResult) -> some View {
        switch result {
        case .sent(let n):
            Label { Text("settings.pushTest.sent \(n)") } icon: { Image(systemName: "checkmark.circle.fill") }
                .foregroundStyle(BrandColor.success)
        case .undelivered:
            Label { Text("settings.pushTest.undelivered") } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                .foregroundStyle(BrandColor.warning)
        case .notRegistered:
            Label { Text("settings.pushTest.notRegistered") } icon: { Image(systemName: "bell.slash") }
                .foregroundStyle(BrandColor.warning)
        case .failed:
            Label { Text("settings.pushTest.failed") } icon: { Image(systemName: "wifi.slash") }
                .foregroundStyle(BrandColor.danger)
        }
    }
}
