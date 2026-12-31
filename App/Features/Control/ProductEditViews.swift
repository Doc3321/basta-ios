import EponaKit
import SwiftUI

// Editing products from the Stock tab and the menu editor (`shop:manage`): the undo toast after
// "מחיקת מוצר" and "מוצרים בארכיון" with restore. The sheet itself is `NewProductSheet` in
// edit mode.

/// A product just deleted: what the toast offers to bring back.
struct DeletedProduct: Equatable, Identifiable {
    let id: UUID
    let name: String
}

/// "״ורדים״ נמחק" with "ביטול" for a few seconds; "ביטול" restores the product
/// (`POST /v1/shop/products/{id}/restore`) and the till, the menu and the stock reload.
struct ProductUndoToast: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var deleted: DeletedProduct?
    let products: ProductsModel
    /// Space kept under the toast (the stand layout's tab bar).
    var bottomInset: CGFloat = Space.s4

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let item = deleted {
                    HStack(spacing: Space.s3) {
                        BrandIcon("trash").foregroundStyle(BrandColor.inkMuted).accessibilityHidden(true)
                        Text("control.product.deletedToast \(item.name)")
                            .font(.subheadline)
                            .foregroundStyle(BrandColor.ink)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("control.product.undo") {
                            deleted = nil
                            Task {
                                if await products.restore(item.id) { await app.scope?.productsChanged() }
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                        .disabled(products.busy)
                    }
                    .padding(.horizontal, Space.s4)
                    .frame(minHeight: 52)
                    .brandSurface(.regular, in: .capsule)
                    .padding(.horizontal, Space.s4)
                    .padding(.bottom, bottomInset)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    .accessibilityElement(children: .contain)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: deleted)
            .task(id: deleted) {
                guard deleted != nil else { return }
                try? await Task.sleep(for: .seconds(6))
                if !Task.isCancelled { deleted = nil }
            }
    }
}

extension View {
    func productUndoToast(_ deleted: Binding<DeletedProduct?>, products: ProductsModel, bottomInset: CGFloat = Space.s4) -> some View {
        modifier(ProductUndoToast(deleted: deleted, products: products, bottomInset: bottomInset))
    }
}

/// "מוצרים בארכיון": products with sales that were deleted; "שחזור" brings one back to the till
/// and the menu.
struct ArchivedProductsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.fmt) private var fmt
    let products: ProductsModel
    @State private var loaded = false

    private var locale: String { AppLocale.current.rawValue }

    var body: some View {
        SitePage(title: Text("control.archive.title")) {
            SiteSections {
                if let problem = products.problem {
                    ProblemBanner(error: problem) { Task { await products.loadArchived() } }
                        .sitePlain()
                }
                if loaded, products.archived.isEmpty, products.problem == nil {
                    ContentUnavailableView {
                        Label("control.archive.empty", icon: "archivebox")
                    } description: {
                        Text("control.archive.emptyBody")
                    }
                    .sitePlain()
                } else if !loaded {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                        .sitePlain()
                }
                if !products.archived.isEmpty {
                    Section {
                        ForEach(products.archived) { p in
                            HStack(spacing: Space.s3) {
                                ProductThumb(name: p.name(locale: locale), path: p.photoUrl, size: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.name(locale: locale)).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                                        .lineLimit(2)
                                    Text(fmt.money(p.priceAgorot)).font(.footnote).monospacedDigit()
                                        .foregroundStyle(BrandColor.inkMuted)
                                }
                                Spacer(minLength: Space.s2)
                                Button("control.archive.restore") {
                                    Task {
                                        if await products.restore(p.id) { await app.scope?.productsChanged() }
                                    }
                                }
                                .buttonStyle(.brandSecondary)
                                .controlSize(.small)
                                .disabled(products.busy)
                            }
                            .frame(minHeight: 52)
                        }
                    } footer: {
                        Text("control.archive.hint")
                    }
                }
            }
        }
        .refreshable { await products.loadArchived() }
        .task {
            products.problem = nil
            await products.loadArchived()
            loaded = true
        }
    }
}
