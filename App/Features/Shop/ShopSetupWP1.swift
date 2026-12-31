import EponaKit
import SwiftUI

// "הגדרות החנות" (the web's `/shop/setup`, `ShopSetup.tsx`): taking orders and payment, sale
// days with pickup places and delivery zones (each with its time slots), the punch card and
// the ready-made products. Each form loads, edits locally and saves the whole thing (`PUT`).

/// The setup's sections (More → Business → הגדרות החנות, `/shop/setup`).
struct ShopSetupHubView: View {
    var body: some View {
        List {
            Section {
                NavigationLink { ShopSettingsScreen() } label: {
                    setupRow("shopSetup.settings", hint: "shopSetup.settingsHint", symbol: "cart.badge.questionmark")
                }
                NavigationLink { ShopFulfilmentScreen() } label: {
                    setupRow("shopSetup.fulfilment", hint: "shopSetup.fulfilmentHint", symbol: "calendar.badge.clock")
                }
                NavigationLink { LoyaltyProgramScreen() } label: {
                    setupRow("shopSetup.loyalty", hint: "shopSetup.loyaltyHint", symbol: "rectangle.stack.badge.plus")
                }
                NavigationLink { ShopTemplatesScreen() } label: {
                    setupRow("shopSetup.templates", hint: "shopSetup.templatesHint", symbol: "plus.square.on.square")
                }
                NavigationLink { ShopCatalogScreen() } label: {
                    setupRow("catalog.title", hint: "shopSetup.catalogHint", symbol: "shippingbox")
                }
            }
            .listRowBackground(BrandColor.surfaceRaised)
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .navigationTitle(Text("hub.shopSetup"))
    }

    private func setupRow(_ title: LocalizedStringKey, hint: LocalizedStringKey, symbol: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                Text(hint).font(.footnote).foregroundStyle(BrandColor.inkMuted)
            }
        } icon: {
            Image(systemName: symbol)
        }
        .padding(.vertical, Space.s1)
    }
}

struct ShopTemplatesScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: ShopTemplatesModel?

    var body: some View {
        Group {
            if let model { ShopTemplatesView(model: model) } else { ProgressView() }
        }
        .task { if model == nil { model = ShopTemplatesModel(api: app.api) } }
    }
}

/// The save button every setup form shares (shows progress, then "נשמר").
private struct SetupSaveButton: View {
    let saving: Bool
    let enabled: Bool
    let save: () -> Void

    var body: some View {
        Button(action: save) {
            if saving { ProgressView() } else { Text("action.save") }
        }
        .disabled(!enabled || saving)
    }
}

private struct SavedNote: View {
    let count: Int
    @State private var visible = false

    var body: some View {
        Group {
            if visible {
                Label("shopSetup.saved", icon: "checkmark.circle.fill")
                    .foregroundStyle(BrandColor.success)
                    .font(.subheadline.weight(.semibold))
            }
        }
        .task(id: count) {
            guard count > 0 else { return }
            visible = true
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { visible = false }
        }
    }
}

enum SetupCopy {
    static func issue(_ issue: SetupIssue) -> LocalizedStringResource {
        switch issue {
        case .placeNameMissing: "shopSetup.issue.placeName"
        case .zoneNameMissing: "shopSetup.issue.zoneName"
        case .slotTimesInvalid: "shopSetup.issue.slotTimes"
        case .capacityInvalid: "shopSetup.issue.capacity"
        case .amountInvalid: "shopSetup.issue.amount"
        case .rewardAmountMissing: "shopSetup.issue.reward"
        case .textTooLong: "shopSetup.issue.tooLong"
        }
    }

    static func method(_ raw: String) -> LocalizedStringResource {
        switch raw {
        case "cash": "pay.cash"
        case "bit": "pay.bit"
        case "card": "pay.card"
        case "paybox": "pay.paybox"
        default: "pay.other"
        }
    }
}

// MARK: taking orders and payment

struct ShopSettingsScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: ShopSettingsModel?

    var body: some View {
        Group {
            if let model { ShopSettingsView(model: model) } else { ProgressView() }
        }
        .navigationTitle(Text("shopSetup.settings"))
        .task { if model == nil { model = ShopSettingsModel(api: app.api) } }
    }
}

struct ShopSettingsView: View {
    @Bindable var model: ShopSettingsModel

    var body: some View {
        Form {
            if let problem = model.problem {
                Section { ProblemBanner(error: problem) { Task { await model.load() } } }
            }
            if model.form != nil {
                fields
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
            Section { SavedNote(count: model.savedCount) }
        }
        .siteGround()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                SetupSaveButton(saving: model.saving, enabled: model.changed) {
                    Task { await model.save() }
                }
            }
        }
        .task { if model.form == nil { await model.load() } }
        .sensoryFeedback(.success, trigger: model.savedCount)
    }

    @ViewBuilder
    private var fields: some View {
        Section {
            Toggle(isOn: bool(\.acceptingOrders, true)) {
                VStack(alignment: .leading) {
                    Text("shopSetup.accepting")
                    Text("shopSetup.acceptingHint").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                }
            }
            Toggle(isOn: bool(\.autoConfirm, true)) {
                VStack(alignment: .leading) {
                    Text("shopSetup.autoConfirm")
                    Text("shopSetup.autoConfirmHint").font(.footnote).foregroundStyle(BrandColor.inkMuted)
                }
            }
        }
        Section("shopSetup.payment") {
            Toggle("shopSetup.payNow", isOn: bool(\.payNow, true))
            Toggle("shopSetup.payLater", isOn: bool(\.payLater, true))
            if model.form?.payLater ?? true {
                ForEach(ShopSettingsRules.methods(selected: model.form?.payLaterMethods ?? []), id: \.self) { method in
                    Toggle(isOn: methodBinding(method)) {
                        Text(SetupCopy.method(method))
                    }
                    .padding(.leading, Space.s4)
                }
            }
        }
        Section {
            Stepper(value: int(\.daysAhead, 14), in: 0...60) {
                LabeledContent("shopSetup.daysAhead") {
                    Text(verbatim: String(model.form?.daysAhead ?? 14)).monospacedDigit()
                }
            }
            Stepper(value: int(\.voidWindowMinutes, 10), in: 0...240, step: 5) {
                LabeledContent("shopSetup.voidWindow") {
                    Text(verbatim: String(model.form?.voidWindowMinutes ?? 10)).monospacedDigit()
                }
            }
        } footer: {
            Text("shopSetup.voidWindowHint")
        }
        Section {
            TextField("shopSetup.introHe", text: text(\.introHe), axis: .vertical)
                .lineLimit(3...8)
            TextField("shopSetup.introEn", text: text(\.introEn), axis: .vertical)
                .lineLimit(3...8)
                .environment(\.layoutDirection, .leftToRight)
        } header: {
            Text("shopSetup.intro")
        }
    }

    private func bool(_ key: WritableKeyPath<ShopSettingsIn, Bool?>, _ fallback: Bool) -> Binding<Bool> {
        Binding(
            get: { model.form?[keyPath: key] ?? fallback },
            set: { model.form?[keyPath: key] = $0 })
    }

    private func int(_ key: WritableKeyPath<ShopSettingsIn, Int?>, _ fallback: Int) -> Binding<Int> {
        Binding(
            get: { model.form?[keyPath: key] ?? fallback },
            set: { model.form?[keyPath: key] = $0 })
    }

    private func text(_ key: WritableKeyPath<ShopSettingsIn, String?>) -> Binding<String> {
        Binding(
            get: { model.form?[keyPath: key] ?? "" },
            set: { model.form?[keyPath: key] = $0 })
    }

    private func methodBinding(_ method: String) -> Binding<Bool> {
        Binding(
            get: { (model.form?.payLaterMethods ?? []).contains(method) },
            set: { _ in
                let list = model.form?.payLaterMethods ?? []
                model.form?.payLaterMethods = ShopSettingsRules.toggled(method, in: list)
            })
    }
}

// MARK: sale days, pickup and delivery

struct ShopFulfilmentScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: FulfilmentModel?

    var body: some View {
        Group {
            if let model { ShopFulfilmentView(model: model) } else { ProgressView() }
        }
        .navigationTitle(Text("shopSetup.fulfilment"))
        .task { if model == nil { model = FulfilmentModel(api: app.api) } }
    }
}

struct ShopFulfilmentView: View {
    @Bindable var model: FulfilmentModel

    var body: some View {
        Form {
            if let problem = model.problem {
                Section { ProblemBanner(error: problem) { Task { await model.load() } } }
            }
            if model.form != nil {
                saleDaysSection
                placesSection
                zonesSection
                if let issue = model.form?.issue {
                    Section {
                        Label {
                            Text(SetupCopy.issue(issue))
                        } icon: {
                            BrandIcon("exclamationmark.circle").foregroundStyle(BrandColor.warning)
                        }
                        .font(.subheadline)
                    }
                }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
            Section { SavedNote(count: model.savedCount) }
        }
        .siteGround()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                SetupSaveButton(saving: model.saving, enabled: model.changed && model.form?.issue == nil) {
                    Task { await model.save() }
                }
            }
        }
        .task { if model.form == nil { await model.load() } }
        .sensoryFeedback(.success, trigger: model.savedCount)
    }

    private var form: Binding<FulfilmentForm> {
        Binding(
            get: { model.form ?? FulfilmentForm() },
            set: { model.form = $0 })
    }

    private var saleDaysSection: some View {
        Section {
            ForEach(form.saleDays) { $day in
                SaleDayRowView(day: $day) {
                    model.form?.saleDays.removeAll { $0.id == day.id }
                }
            }
            if (model.form?.saleDays.count ?? 0) < FulfilmentForm.maxSaleDays {
                Button("shopSetup.addSaleDay", systemImage: "plus") {
                    model.form?.saleDays.append(SaleDayRow())
                }
            }
        } header: {
            Text("shopSetup.saleDays")
        } footer: {
            Text("shopSetup.saleDaysHint")
        }
    }

    private var placesSection: some View {
        Section {
            ForEach(form.places) { $place in
                NavigationLink {
                    PlaceEditor(place: $place, branches: model.branches) {
                        model.form?.places.removeAll { $0.id == place.id }
                    }
                } label: {
                    summaryRow(name: place.nameHe, detail: place.address, slots: place.slots.count)
                }
            }
            if (model.form?.places.count ?? 0) < FulfilmentForm.maxPlaces {
                Button("shopSetup.addPlace", systemImage: "plus") {
                    model.form?.places.append(PlaceRow(branchId: model.defaultBranch))
                }
            }
        } header: {
            Text("shopSetup.pickup")
        } footer: {
            Text("shopSetup.fulfilmentBranchHint")
        }
    }

    private var zonesSection: some View {
        Section {
            ForEach(form.zones) { $zone in
                NavigationLink {
                    ZoneEditor(zone: $zone, branches: model.branches) {
                        model.form?.zones.removeAll { $0.id == zone.id }
                    }
                } label: {
                    summaryRow(name: zone.nameHe, detail: zone.areas.joined(separator: ", "), slots: zone.slots.count)
                }
            }
            if (model.form?.zones.count ?? 0) < FulfilmentForm.maxZones {
                Button("shopSetup.addZone", systemImage: "plus") {
                    model.form?.zones.append(ZoneRow(branchId: model.defaultBranch))
                }
            }
        } header: {
            Text("shopSetup.delivery")
        }
    }

    private func summaryRow(name: String, detail: String, slots: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if name.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("shopSetup.unnamed").foregroundStyle(BrandColor.warning)
            } else {
                Text(verbatim: name).font(.body.weight(.semibold))
            }
            if !detail.isEmpty {
                Text(verbatim: detail).font(.footnote).foregroundStyle(BrandColor.inkMuted).lineLimit(1)
            }
            Text("shopSetup.slotsCount \(slots)").font(.caption).foregroundStyle(BrandColor.inkMuted)
        }
    }
}

private struct SaleDayRowView: View {
    @Binding var day: SaleDayRow
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            if let date = day.onDate {
                LabeledContent("shopSetup.onDate") {
                    Text(verbatim: Bidi.ltr(JerusalemTime.shortDate(date))).monospacedDigit()
                }
            } else {
                Picker("shopSetup.weekday", selection: weekday) {
                    ForEach(0..<7, id: \.self) { d in
                        Text(verbatim: WeekdayName.name(d)).tag(d)
                    }
                }
            }
            Stepper(value: $day.cutoffDaysBefore, in: 0...14) {
                LabeledContent("shopSetup.cutoffDays") {
                    Text(verbatim: String(day.cutoffDaysBefore)).monospacedDigit()
                }
            }
            DatePicker("shopSetup.cutoffTime", selection: minutesPickerBinding($day.cutoffMinute), displayedComponents: .hourAndMinute)
                .environment(\.timeZone, ClockMinutes.zone)
            Toggle("shopSetup.closedDay", isOn: $day.closed)
        }
        .swipeActions {
            Button("shopSetup.remove", role: .destructive, action: remove)
        }
        .contextMenu {
            Button("shopSetup.remove", systemImage: "trash", role: .destructive, action: remove)
        }
    }

    private var weekday: Binding<Int> {
        Binding(get: { day.weekday ?? 5 }, set: { day.weekday = $0 })
    }
}

/// The stand a place or zone belongs to (only when the business has more than one).
private struct BranchPicker: View {
    @Binding var branch: UUID?
    let branches: [BranchOut]

    var body: some View {
        if branches.count > 1 {
            Picker("shopSetup.branch", selection: $branch) {
                Text("shopSetup.defaultBranch").tag(UUID?.none)
                ForEach(branches) { b in
                    Text(verbatim: b.name).tag(UUID?.some(b.id))
                }
            }
        }
    }
}

/// Time slots ("08:00–10:00, 20 orders").
private struct SlotsSection: View {
    @Binding var slots: [SlotRow]

    var body: some View {
        Section {
            ForEach($slots) { $slot in
                VStack(alignment: .leading, spacing: Space.s2) {
                    DatePicker("shopSetup.from", selection: minutesPickerBinding($slot.startMinute), displayedComponents: .hourAndMinute)
                    DatePicker("shopSetup.to", selection: minutesPickerBinding($slot.endMinute), displayedComponents: .hourAndMinute)
                    LabeledContent("shopSetup.capacity") {
                        TextField("shopSetup.noLimit", text: $slot.capacityText)
                            .keyboardType(.numberPad)
                            .ltrInput(.trailing)
                            .frame(maxWidth: 120)
                    }
                    if slot.endMinute <= slot.startMinute {
                        Text("shopSetup.issue.slotTimes").font(.footnote).foregroundStyle(BrandColor.warning)
                    }
                }
                .environment(\.timeZone, ClockMinutes.zone)
                .swipeActions {
                    Button("shopSetup.remove", role: .destructive) {
                        slots.removeAll { $0.id == slot.id }
                    }
                }
                .contextMenu {
                    Button("shopSetup.remove", systemImage: "trash", role: .destructive) {
                        slots.removeAll { $0.id == slot.id }
                    }
                }
            }
            if slots.count < FulfilmentForm.maxSlots {
                Button("shopSetup.addSlot", systemImage: "plus") {
                    let start = slots.last.map { min($0.endMinute, 1380) } ?? 480
                    slots.append(SlotRow(startMinute: start, endMinute: min(start + 120, 1439)))
                }
            }
        } header: {
            Text("shopSetup.slots")
        } footer: {
            Text("shopSetup.capacityHint")
        }
    }
}

private struct PlaceEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var place: PlaceRow
    let branches: [BranchOut]
    let remove: () -> Void
    @State private var confirmRemove = false

    var body: some View {
        Form {
            Section {
                TextField("shopSetup.placeName", text: $place.nameHe)
                TextField("shopSetup.placeNameEn", text: $place.nameEn)
                    .environment(\.layoutDirection, .leftToRight)
                TextField("shopSetup.address", text: $place.address)
                BranchPicker(branch: $place.branchId, branches: branches)
                Toggle("shopSetup.active", isOn: $place.active)
            }
            SlotsSection(slots: $place.slots)
            Section {
                Button("shopSetup.removePlace", systemImage: "trash", role: .destructive) { confirmRemove = true }
            }
        }
        .siteGround()
        .navigationTitle(place.nameHe.isEmpty ? Text("shopSetup.newPlace") : Text(verbatim: place.nameHe))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(Text("shopSetup.removePlace"), isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("shopSetup.remove", role: .destructive) {
                dismiss()
                remove()
            }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("shopSetup.removeHint")
        }
    }
}

private struct ZoneEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var zone: ZoneRow
    let branches: [BranchOut]
    let remove: () -> Void
    @State private var confirmRemove = false

    var body: some View {
        Form {
            Section {
                TextField("shopSetup.zoneName", text: $zone.nameHe)
                TextField("shopSetup.zoneNameEn", text: $zone.nameEn)
                    .environment(\.layoutDirection, .leftToRight)
                TextField("shopSetup.areas", text: $zone.areasText, axis: .vertical)
                    .lineLimit(1...4)
                BranchPicker(branch: $zone.branchId, branches: branches)
                Toggle("shopSetup.active", isOn: $zone.active)
            } footer: {
                Text("shopSetup.areasHint")
            }
            Section {
                moneyRow("shopSetup.fee", text: $zone.feeText, placeholder: "shopSetup.free")
                moneyRow("shopSetup.minimum", text: $zone.minimumText, placeholder: "shopSetup.none")
                moneyRow("shopSetup.freeOver", text: $zone.freeOverText, placeholder: "shopSetup.never")
            } header: {
                Text("shopSetup.zonePrices")
            }
            SlotsSection(slots: $zone.slots)
            Section {
                Button("shopSetup.removeZone", systemImage: "trash", role: .destructive) { confirmRemove = true }
            }
        }
        .siteGround()
        .navigationTitle(zone.nameHe.isEmpty ? Text("shopSetup.newZone") : Text(verbatim: zone.nameHe))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(Text("shopSetup.removeZone"), isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("shopSetup.remove", role: .destructive) {
                dismiss()
                remove()
            }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("shopSetup.removeHint")
        }
    }

    private func moneyRow(_ title: LocalizedStringKey, text: Binding<String>, placeholder: LocalizedStringKey) -> some View {
        LabeledContent(title) {
            HStack(spacing: Space.s1) {
                TextField(placeholder, text: text)
                    .keyboardType(.decimalPad)
                    .ltrInput(.trailing)
                    .monospacedDigit()
                    .frame(maxWidth: 110)
                Text(verbatim: "₪").foregroundStyle(BrandColor.inkMuted)
            }
        }
    }
}

// MARK: the punch card

struct LoyaltyProgramScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: LoyaltyModel?

    var body: some View {
        Group {
            if let model { LoyaltyProgramView(model: model) } else { ProgressView() }
        }
        .navigationTitle(Text("shopSetup.loyalty"))
        .task { if model == nil { model = LoyaltyModel(api: app.api) } }
    }
}

struct LoyaltyProgramView: View {
    @Bindable var model: LoyaltyModel
    @State private var edited = false

    var body: some View {
        Form {
            if let problem = model.problem {
                Section { ProblemBanner(error: problem) { Task { await model.load() } } }
            }
            if model.form != nil {
                fields
                if let issue = model.issue {
                    Section {
                        Label {
                            Text(SetupCopy.issue(issue))
                        } icon: {
                            BrandIcon("exclamationmark.circle").foregroundStyle(BrandColor.warning)
                        }
                        .font(.subheadline)
                    }
                }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
            Section { SavedNote(count: model.savedCount) }
        }
        .siteGround()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                SetupSaveButton(saving: model.saving, enabled: edited && model.issue == nil) {
                    Task {
                        if await model.save() { edited = false }
                    }
                }
            }
        }
        .task { if model.form == nil { await model.load() } }
        .sensoryFeedback(.success, trigger: model.savedCount)
    }

    @ViewBuilder
    private var fields: some View {
        Section {
            Toggle("shopSetup.loyaltyOn", isOn: Binding(
                get: { model.form?.enabled ?? false },
                set: { model.form?.enabled = $0; edited = true }))
        } footer: {
            Text("shopSetup.loyaltyHint")
        }
        Section {
            Stepper(value: Binding(
                get: { model.form?.punchesNeeded ?? 10 },
                set: { model.form?.punchesNeeded = $0; edited = true }), in: 2...50) {
                LabeledContent("shopSetup.punches") {
                    Text(verbatim: String(model.form?.punchesNeeded ?? 10)).monospacedDigit()
                }
            }
            Picker("shopSetup.countBy", selection: Binding(
                get: { model.form?.countBy ?? "item" },
                set: { model.form?.countBy = $0; edited = true })) {
                Text("shopSetup.countItem").tag("item")
                Text("shopSetup.countOrder").tag("order")
            }
            Picker("shopSetup.reward", selection: Binding(
                get: { model.form?.rewardKind ?? "free_item" },
                set: { model.form?.rewardKind = $0; edited = true })) {
                Text("shopSetup.rewardFree").tag("free_item")
                Text("shopSetup.rewardAmount").tag("amount")
            }
            if model.form?.rewardKind == "amount" {
                LabeledContent("shopSetup.rewardValue") {
                    HStack(spacing: Space.s1) {
                        TextField("shopSetup.rewardValue", text: Binding(
                            get: { model.amountText },
                            set: { model.amountText = $0; edited = true }))
                            .keyboardType(.decimalPad)
                            .ltrInput(.trailing)
                            .monospacedDigit()
                            .frame(maxWidth: 110)
                        Text(verbatim: "₪").foregroundStyle(BrandColor.inkMuted)
                    }
                }
            }
        }
        Section {
            TextField("shopSetup.cardTitle", text: Binding(
                get: { model.form?.titleHe ?? "" },
                set: { model.form?.titleHe = $0; edited = true }))
            TextField("shopSetup.cardTitleEn", text: Binding(
                get: { model.form?.titleEn ?? "" },
                set: { model.form?.titleEn = $0; edited = true }))
                .environment(\.layoutDirection, .leftToRight)
        } footer: {
            Text("shopSetup.cardTitleHint")
        }
    }
}
