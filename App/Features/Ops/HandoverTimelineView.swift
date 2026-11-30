import EponaKit
import SwiftUI

/// Managers' shift handovers: who's at each stand now, disputes to settle, and per stand and day
/// who was responsible when, with each person's own sales, missing stock and cash.
struct HandoverTimelineView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Bindable var model: HandoverTimelineModel
    @State private var resolving: HandoverOut?

    var body: some View {
        List {
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }.listRowBackground(Color.clear)
            }
            Section("handover.manager.holders") {
                if model.holders.isEmpty { Text("handover.manager.noShifts").foregroundStyle(BrandColor.inkMuted) }
                ForEach(model.holders) { h in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(h.branchName).font(.subheadline.weight(.semibold))
                            if let name = h.name {
                                HStack(spacing: Space.s1) {
                                    Text(name)
                                    if let since = h.since { Text("handover.manager.since \(fmt.clock(since))") }
                                }
                                .font(.caption)
                                .foregroundStyle(BrandColor.inkMuted)
                            } else {
                                Text("handover.manager.nobody").font(.caption).foregroundStyle(BrandColor.inkMuted)
                            }
                        }
                        Spacer()
                        if h.pendingHandoverId != nil {
                            ToneBadge(text: Text("handover.manager.pending"), tone: .warning)
                        } else if h.viaHandover {
                            ToneBadge(text: Text("handover.manager.viaHandover"), tone: .info)
                        }
                    }
                }
            }
            if !model.disputes.isEmpty {
                Section {
                    ForEach(model.disputes) { d in
                        HStack {
                            Text("handover.manager.disputeLine \(d.branchName) \(d.fromName) \(d.toName ?? "—") \(d.disputedUnits)")
                                .font(.subheadline)
                            Spacer()
                            if app.session.capabilities.manageOps {
                                Button("handover.manager.resolve") { resolving = d }
                                    .buttonStyle(.glassProminent)
                                    .controlSize(.small)
                            }
                        }
                    }
                } header: {
                    Text("handover.manager.disputes")
                } footer: {
                    Text("handover.manager.disputesHint")
                }
            }
            Section {
                if model.branches.count > 1 {
                    Picker("handover.manager.branch", selection: Binding(
                        get: { model.branch ?? model.branches.first?.id ?? UUID() },
                        set: { id in Task { await model.select(branch: id) } })) {
                        ForEach(model.branches) { b in Text(b.name).tag(b.id) }
                    }
                }
                HStack {
                    Button { Task { await model.shift(days: -1) } } label: { Image(systemName: "chevron.backward") }
                        .accessibilityLabel(Text("handover.manager.prevDay"))
                    Spacer()
                    Text(fmt.day(model.day)).font(.headline)
                    Spacer()
                    Button { Task { await model.shift(days: 1) } } label: { Image(systemName: "chevron.forward") }
                        .disabled(model.day >= JerusalemTime.today())
                        .accessibilityLabel(Text("handover.manager.nextDay"))
                }
                .buttonStyle(.borderless)
            }
            if let t = model.timeline {
                Section {
                    if t.segments.isEmpty { Text("handover.manager.noShifts").foregroundStyle(BrandColor.inkMuted) }
                    ForEach(Array(t.segments.enumerated()), id: \.offset) { _, seg in
                        HStack(alignment: .top) {
                            Text(verbatim: fmt.clock(seg.start) + (seg.end.map { "–" + fmt.clock($0) } ?? ""))
                                .font(.subheadline)
                                .monospacedDigit()
                            VStack(alignment: .leading, spacing: 2) {
                                Text(seg.name).font(.subheadline.weight(.semibold))
                                Text(HandoverCopy.ended(seg.endedBy)).font(.caption).foregroundStyle(BrandColor.inkMuted)
                            }
                        }
                    }
                } header: {
                    Text("handover.manager.whoWhen \(t.branchName)")
                }
                Section("handover.manager.people") {
                    ForEach(t.people) { p in
                        VStack(alignment: .leading, spacing: Space.s1) {
                            HStack {
                                Text(p.name).font(.subheadline.weight(.semibold))
                                if p.holding { ToneBadge(text: Text("handover.manager.holdingNow"), tone: .success) }
                                Spacer()
                                Text(fmt.money(p.salesAgorot)).monospacedDigit()
                            }
                            HStack(spacing: Space.s3) {
                                Text("handover.manager.salesN \(p.sales)")
                                if p.missingUnits > 0 { Text("close.missingTotal \(p.missingUnits)").foregroundStyle(BrandColor.danger) }
                                if let gap = p.cashGapAgorot {
                                    Text("handover.manager.cashGapIs \(fmt.signedMoney(gap))")
                                } else {
                                    Text("handover.manager.notClosed")
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                }
                Section("handover.manager.handovers") {
                    if t.handovers.isEmpty { Text("handover.manager.noHandovers").foregroundStyle(BrandColor.inkMuted) }
                    ForEach(t.handovers) { h in
                        VStack(alignment: .leading, spacing: Space.s1) {
                            HStack {
                                Text("handover.manager.handoverLine \(h.fromName) \(h.toName ?? String(localized: "handover.nextWorker"))")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                ToneBadge(text: Text(HandoverCopy.status(h.status)), tone: HandoverCopy.tone(h.status))
                            }
                            Text("handover.manager.handoverNumbers \(h.missingUnits) \(fmt.money(h.cashCountedAgorot)) \(fmt.signedMoney(h.cashGapAgorot))")
                                .font(.caption)
                                .foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .refreshable { await model.load() }
        .task { await model.load() }
        .sheet(item: $resolving) { h in
            NavigationStack { ResolveHandoverSheet(model: model, handover: h) }
                .presentationDetents([.medium, .large])
        }
    }
}

enum HandoverCopy {
    static func status(_ s: HandoverStatus) -> LocalizedStringResource {
        switch s {
        case .pending: "handover.status.pending"
        case .accepted: "handover.status.accepted"
        case .disputed: "handover.status.disputed"
        case .resolved: "handover.status.resolved"
        case .cancelled, .unknown: "handover.status.cancelled"
        }
    }

    static func tone(_ s: HandoverStatus) -> Tone {
        switch s {
        case .pending: .info
        case .accepted, .resolved: .success
        case .disputed: .danger
        case .cancelled, .unknown: .neutral
        }
    }

    static func ended(_ e: HandoverSegmentEnd) -> LocalizedStringResource {
        switch e {
        case .handover: "handover.ended.handover"
        case .close: "handover.ended.close"
        case .clockOut: "handover.ended.clockOut"
        case .open, .unknown: "handover.ended.open"
        }
    }
}

/// Settling a dispute: each disputed line, the cash, who answers for the difference.
struct ResolveHandoverSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    let model: HandoverTimelineModel
    let handover: HandoverOut
    @State private var attribution: HandoverAttribution = .outgoing
    @State private var note = ""

    var body: some View {
        let h = handover
        Form {
            Section {
                Text("handover.manager.resolveBody \(h.fromName) \(h.toName ?? "—")").font(.subheadline)
                ForEach(h.lines.filter { ($0.accepted ?? $0.counted) != $0.counted }) { line in
                    Text("handover.manager.disputedLine \(line.name(locale: AppLocale.current.rawValue)) \(line.counted) \(line.accepted ?? line.counted)")
                        .font(.footnote)
                }
                if let accepted = h.cashAcceptedAgorot, accepted != h.cashCountedAgorot {
                    Text("handover.manager.disputedCash \(fmt.money(h.cashCountedAgorot)) \(fmt.money(accepted))").font(.footnote)
                }
                if let note = h.disputeNote, !note.isEmpty { Text(note).font(.footnote).foregroundStyle(BrandColor.inkMuted) }
            }
            Section("handover.manager.attribute") {
                Picker("handover.manager.attribute", selection: $attribution) {
                    Text("handover.manager.toOutgoing \(h.fromName)").tag(HandoverAttribution.outgoing)
                    Text("handover.manager.toIncoming \(h.toName ?? "—")").tag(HandoverAttribution.incoming)
                    Text("handover.manager.toNone").tag(HandoverAttribution.none)
                }
                .pickerStyle(.inline)
                .labelsHidden()
                TextField("handover.manager.resolveNote", text: $note, axis: .vertical).lineLimit(1...3)
            }
            if let problem = model.problem { ProblemBanner(error: problem).listRowBackground(Color.clear) }
        }
        .navigationTitle(Text("handover.manager.resolveTitle"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("action.cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("handover.manager.resolve") {
                    Task { if await model.resolve(h, to: attribution, note: note) { dismiss() } }
                }
                .disabled(model.busy)
            }
        }
    }
}
