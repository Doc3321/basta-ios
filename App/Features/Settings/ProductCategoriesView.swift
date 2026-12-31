import EponaKit
import SwiftUI

// Product categories (`shop:manage`; the web's `CatalogScreen` categories): add one, rename it
// (Hebrew and English), hide it from the till and the store, drag to reorder ("ערוך"), delete it
// (its products stay, without a category). Reached from Stock and from the product sheet, where
// a product picks its category.

struct ProductCategoriesScreen: View {
    @Environment(AppModel.self) private var app
    /// After any change: the categories as the server has them now.
    var changed: ([ShopCategoryOut]) -> Void = { _ in }

    var body: some View { ProductCategoriesHost(api: app.api, changed: changed) }
}

private struct ProductCategoriesHost: View {
    @Environment(AppModel.self) private var app
    @State private var model: ProductCategoriesModel
    let changed: ([ShopCategoryOut]) -> Void

    init(api: APIClient, changed: @escaping ([ShopCategoryOut]) -> Void) {
        _model = State(initialValue: ProductCategoriesModel(api: api))
        self.changed = changed
    }

    var body: some View {
        ProductCategoriesView(model: model)
            .onChange(of: model.revision) { _, _ in
                changed(model.categories)
                // The till's tiles and the menu group by category.
                Task { await app.scope?.productsChanged() }
            }
    }
}

struct ProductCategoriesView: View {
    @Bindable var model: ProductCategoriesModel
    @State private var renaming: ShopCategoryOut?
    @State private var nameHe = ""
    @State private var nameEn = ""
    @State private var deleting: ShopCategoryOut?
    @FocusState private var adding: Bool

    var body: some View {
        List {
            if let problem = model.problem {
                ProblemBanner(error: problem) { Task { await model.load() } }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
            Section {
                HStack(spacing: Space.s3) {
                    TextField("control.categories.new", text: $model.newName)
                        .focused($adding)
                        .submitLabel(.done)
                        .onSubmit { Task { await model.add() } }
                    Button {
                        Task { await model.add() }
                    } label: {
                        HStack(spacing: Space.s1) {
                            if model.busy { ProgressView().controlSize(.small) } else { BrandIcon("plus") }
                            Text("control.categories.add")
                        }
                        .frame(minHeight: 36)
                    }
                    .buttonStyle(.brandSecondary)
                    .disabled(!model.canAdd)
                }
            } footer: {
                Text("control.categories.hint")
            }
            Section {
                if model.loaded && model.categories.isEmpty {
                    Text("control.categories.empty").font(.subheadline).foregroundStyle(BrandColor.inkMuted)
                }
                ForEach(model.categories) { c in
                    Button {
                        nameHe = c.nameHe
                        nameEn = c.nameEn ?? ""
                        renaming = c
                    } label: {
                        HStack(spacing: Space.s3) {
                            Image(systemName: c.hidden == true ? "eye.slash" : "tag")
                                .foregroundStyle(c.hidden == true ? BrandColor.inkMuted : BrandColor.meadow)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: c.nameHe).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                                if let en = c.nameEn, !en.isEmpty {
                                    Text(verbatim: en).font(.caption).foregroundStyle(BrandColor.inkMuted)
                                }
                            }
                            Spacer(minLength: Space.s2)
                            if c.hidden == true {
                                ToneBadge(text: Text("control.categories.hidden"), tone: .neutral)
                            }
                        }
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("control.categories.renameHint"))
                    .swipeActions(edge: .trailing) {
                        Button("control.categories.delete", systemImage: "trash", role: .destructive) { deleting = c }
                        Button(c.hidden == true ? LocalizedStringKey("control.categories.show") : LocalizedStringKey("control.categories.hide"),
                               systemImage: c.hidden == true ? "eye" : "eye.slash") {
                            Task { await model.setHidden(c, c.hidden != true) }
                        }
                        .tint(BrandColor.inkMuted)
                    }
                    .contextMenu {
                        Button(c.hidden == true ? LocalizedStringKey("control.categories.show") : LocalizedStringKey("control.categories.hide"),
                               systemImage: c.hidden == true ? "eye" : "eye.slash") {
                            Task { await model.setHidden(c, c.hidden != true) }
                        }
                        Button("control.categories.delete", systemImage: "trash", role: .destructive) { deleting = c }
                    }
                }
                .onMove { source, destination in
                    Task { await model.move(from: Array(source), to: destination) }
                }
            } header: {
                Text("control.categories.listTitle")
            } footer: {
                if !model.categories.isEmpty { Text("control.categories.orderHint") }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Backdrop())
        .navigationTitle(Text("control.categories.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.categories.count > 1 {
                ToolbarItem(placement: .topBarTrailing) { EditButton() }
            }
        }
        .alert(Text("control.categories.renameTitle"), isPresented: Binding(
            get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("control.categories.nameHe", text: $nameHe)
            TextField("control.categories.nameEn", text: $nameEn)
            Button("action.save") {
                if let c = renaming { Task { await model.rename(c, he: nameHe, en: nameEn) } }
            }
            .disabled(!CategoryLogic.validName(nameHe))
            Button("action.cancel", role: .cancel) {}
        }
        .confirmationDialog(
            Text("control.categories.deleteTitle \(deleting?.nameHe ?? "")"),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { c in
            Button("control.categories.delete", role: .destructive) { Task { await model.delete(c) } }
            Button("action.cancel", role: .cancel) {}
        } message: { _ in
            Text("control.categories.deleteHint")
        }
        .refreshable { await model.load() }
        .task { await model.load() }
    }
}
