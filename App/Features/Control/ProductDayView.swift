import EponaKit
import SwiftUI

/// The product opened from the stock screen's "מה נמכר היום".
struct ProductDayTarget: Identifiable, Hashable {
    let id: UUID
    let branch: UUID?
}

/// One product today (`GET /v1/stall-ops/products/{id}/today`, like the web's `ProductDay`):
/// units sold out of handed out, left, and its money by cash / Bit / PayBox, in the product's own
/// counting word so strawberry boxes never read as bunches.
struct ProductDayView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    @Environment(\.dismiss) private var dismiss
    let target: ProductDayTarget
    @State private var day: ProductDayOut?
    @State private var failed = false
    @State private var customWord = ""
    @State private var saving = false
    @State private var saveError: Error?

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        NavigationStack {
            SitePage(title: day.map { Text("control.productDay.title \($0.name(locale: locale))") } ?? Text("control.productDay.open")) {
                SiteSections {
                    if let d = day {
                        let unit = d.unit(locale: locale)
                        Section {
                            HStack(spacing: Space.s3) {
                                ProductThumb(name: d.name(locale: locale), path: d.photoUrl, size: 56)
                                Text("control.productDay.soldOf \(d.sold ?? 0) \(d.supplied ?? 0) \(unit)")
                                    .font(.title3.weight(.semibold)).monospacedDigit()
                            }
                            Text("control.productDay.left \(d.left ?? 0) \(unit)")
                                .font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                        }
                        Section {
                            Text(fmt.money(ControlMoney.whole(d.revenueAgorot ?? 0)))
                                .font(.title2.weight(.bold)).monospacedDigit()
                            if (d.revenueAgorot ?? 0) > 0 {
                                MethodStrip(byMethod: d.byMethod ?? [:])
                            } else {
                                Text("control.productDay.noSales").foregroundStyle(BrandColor.inkMuted)
                            }
                            if let held = d.heldAgorot, held > 0 {
                                Text("control.productDay.held \(fmt.money(held))")
                                    .font(.footnote).foregroundStyle(BrandColor.inkMuted)
                            }
                        } header: {
                            Text("control.productDay.money")
                        } footer: {
                            Text("control.productDay.sales \(d.salesCount ?? 0)")
                        }
                        if let stands = d.stands, stands.count > 1 {
                            Section("control.productDay.byStand") {
                                ForEach(stands) { s in
                                    VStack(alignment: .leading, spacing: Space.s1) {
                                        Text(verbatim: s.name).font(.body.weight(.semibold))
                                        Text("control.productDay.standLine \(s.sold ?? 0) \(s.supplied ?? 0) \(unit) \(fmt.money(ControlMoney.whole(s.revenueAgorot ?? 0)))")
                                            .font(.footnote).monospacedDigit()
                                        MethodStrip(byMethod: s.byMethod ?? [:])
                                    }
                                }
                            }
                        }
                        if app.session.capabilities.manageShop {
                            countedIn(d)
                        }
                    } else if failed {
                        Text("control.productDay.failed").foregroundStyle(BrandColor.inkMuted)
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close") { dismiss() }
                }
            }
            .task { await load() }
            .refreshable { await load() }
        }
    }

    /// "נספר ב־": the business's word, boxes, or the owner's own; a product in its own word is
    /// counted apart on the home screen (strawberries never add into the bunches).
    @ViewBuilder
    private func countedIn(_ d: ProductDayOut) -> some View {
        let own = (d.ownUnitHe ?? "").trimmingCharacters(in: .whitespaces)
        let business = locale == "en" ? (d.businessUnitEn ?? "") : (d.businessUnitHe ?? "")
        Section {
            if let saveError { ProblemBanner(error: APIError.from(saveError)) }
            Button {
                // The business's word stored on the product: boxed fruit counted in bunches anyway.
                Task { await saveWord(he: d.businessUnitHe ?? "", en: d.businessUnitEn ?? "") }
            } label: {
                choice(Text(verbatim: business), on: own.isEmpty || own == d.businessUnitHe)
            }
            Button {
                Task { await saveWord(he: "קופסאות", en: "boxes") }
            } label: {
                choice(Text("control.productDay.boxes"), on: own == "קופסאות")
            }
            HStack {
                TextField("control.productDay.customWord", text: $customWord)
                    .textInputAutocapitalization(.never).fieldStyle()
                Button("control.productDay.saveWord") {
                    let w = customWord.trimmingCharacters(in: .whitespaces)
                    Task { await saveWord(he: w, en: w) }
                }
                .disabled(saving || customWord.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } header: {
            Text("control.productDay.countedIn")
        } footer: {
            Text("control.productDay.countedInHow")
        }
        .disabled(saving)
        .onAppear {
            if customWord.isEmpty, !own.isEmpty, own != "קופסאות", own != d.businessUnitHe { customWord = own }
        }
    }

    private func choice(_ label: Text, on: Bool) -> some View {
        HStack {
            label.foregroundStyle(BrandColor.ink)
            Spacer()
            if on { BrandIcon("checkmark").foregroundStyle(BrandColor.meadow) }
        }
        .frame(minHeight: 44)
    }

    private func saveWord(he: String, en: String) async {
        saving = true
        defer { saving = false }
        var patch = ShopProductPatch()
        patch.unitHe = String(he.prefix(24))
        patch.unitEn = String(en.prefix(24))
        do {
            _ = try await app.api.send(API.patchShopProduct(target.id, patch))
            saveError = nil
            await load()
            await app.scope?.control.load()
        } catch {
            saveError = error
        }
    }

    private func load() async {
        do {
            day = try await app.api.send(API.getProductDay(product: target.id, branch: target.branch))
            failed = false
        } catch {
            failed = day == nil
        }
    }
}
