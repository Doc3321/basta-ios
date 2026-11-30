import EponaKit
import SwiftUI

// "ממתינים לאישור" (Employees, `staff:manage`): people who asked to join through an open team
// link. Each row: photo or initials, name, phone, the stands (if any) and when; אשר creates the
// worker and the sign-in (choosing stands first is optional: approved without one, the owner
// assigns it later from the worker's screen; only a stand-limited manager still gets 422
// `stands-required`), דחה (after a confirmation) creates nothing. The joining itself happens on
// the web join page.

enum JoinRequestCopy {
    static func notice(_ n: JoinRequestsModel.Notice) -> LocalizedStringResource {
        switch n {
        case .approved(let name): "control.join.approved \(name)"
        case .rejected(let name): "control.join.rejected \(name)"
        }
    }
}

/// One request with its actions.
struct JoinRequestRow: View {
    @Environment(\.fmt) private var fmt
    let request: JoinRequestOut
    let stands: [BranchOut]
    let busy: Bool
    let approve: ([UUID]) -> Void
    let reject: () -> Void
    @State private var picked: Set<UUID> = []

    /// Joiners don't pick a stand: choosing one here is optional.
    private var noStand: Bool { request.branchIds.isEmpty && picked.isEmpty }

    private var standNames: String {
        if picked.isEmpty || picked == Set(request.branchIds) {
            return request.branchNames.joined(separator: ", ")
        }
        return stands.filter { picked.contains($0.id) }.map(\.name).joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(alignment: .top, spacing: Space.s3) {
                WorkerFace(name: request.name, photo: request.photoUrl, size: 48, id: request.id)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: request.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(BrandColor.ink)
                    Text(verbatim: fmt.phone(request.phone))
                        .font(.subheadline)
                        .foregroundStyle(BrandColor.inkMuted)
                        .monospacedDigit()
                    Label {
                        if noStand {
                            Text("control.join.noStandYet")
                        } else {
                            Text(verbatim: standNames).lineLimit(2)
                        }
                    } icon: {
                        Image(systemName: "mappin.and.ellipse")
                    }
                    .font(.caption)
                    .foregroundStyle(BrandColor.inkMuted)
                    Text("control.join.requested \(fmt.dateTime(request.createdAt))")
                        .font(.caption)
                        .foregroundStyle(BrandColor.inkMuted)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: Space.s2) {
                Button {
                    approve(picked.isEmpty ? request.branchIds : Array(picked))
                } label: {
                    HStack {
                        if busy { ProgressView() }
                        Text("control.join.approve")
                    }
                    .frame(minHeight: 36)
                }
                .buttonStyle(.glassProminent)
                .disabled(busy)
                Button(role: .destructive, action: reject) {
                    Text("control.join.reject").frame(minHeight: 36)
                }
                .buttonStyle(.glass)
                .disabled(busy)
                Spacer(minLength: 0)
                if stands.count > 1 {
                    Menu {
                        ForEach(stands) { b in
                            Toggle(isOn: Binding(
                                get: { current.contains(b.id) },
                                set: { on in
                                    var next = current
                                    if on { next.insert(b.id) } else { next.remove(b.id) }
                                    picked = next
                                })) {
                                Text(b.name)
                            }
                        }
                    } label: {
                        if noStand {
                            Label("control.join.assignStandOptional", systemImage: "mappin.and.ellipse")
                                .frame(minHeight: 36)
                        } else {
                            Image(systemName: "mappin.and.ellipse")
                                .frame(width: 36, height: 36)
                        }
                    }
                    .menuActionDismissBehavior(.disabled)
                    .accessibilityLabel(Text(noStand ? LocalizedStringKey("control.join.assignStandOptional")
                                                      : LocalizedStringKey("control.join.changeStand")))
                }
            }
        }
        .padding(.vertical, Space.s1)
        .onAppear {
            // A business with one stand: it's that one.
            if request.branchIds.isEmpty, picked.isEmpty, stands.count == 1, let only = stands.first {
                picked = [only.id]
            }
        }
    }

    private var current: Set<UUID> { picked.isEmpty ? Set(request.branchIds) : picked }
}
