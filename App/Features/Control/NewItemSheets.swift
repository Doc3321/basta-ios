import EponaKit
import SwiftUI

// "+ מוצר חדש" (Stock tab, menu editor) and "+ עובד חדש" (Employees) with the employee-app
// invite: a link shared through WhatsApp / Messages, copied, or sent by SMS.

/// A photo slot for a form: the picked image, or a calm placeholder; camera or library through
/// the app's photo helper.
struct PhotoPickField: View {
    @Binding var jpeg: Data?
    let circle: Bool
    let title: LocalizedStringKey
    /// Edit mode: the photo the product already has (its signed link), shown until replaced.
    var existingPath: String? = nil
    /// "הסר תמונה" on the existing photo.
    var removeExisting: (() -> Void)? = nil
    @State private var camera = false
    @State private var library = false
    @State private var menu = false

    private var hasPhoto: Bool { jpeg != nil || existingPath != nil }

    var body: some View {
        HStack(spacing: Space.s4) {
            ZStack {
                if circle {
                    Circle().fill(BrandColor.surfaceSunken)
                } else {
                    RoundedRectangle(cornerRadius: Radius.md).fill(BrandColor.surfaceSunken)
                }
                if let jpeg, let image = UIImage(data: jpeg) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if let existingPath {
                    SignedThumb(path: existingPath, size: 72, circle: circle)
                } else {
                    Image(systemName: circle ? "person.crop.circle" : "photo")
                        .font(.title2)
                        .foregroundStyle(BrandColor.inkMuted)
                }
            }
            .frame(width: 72, height: 72)
            .clipShape(circle ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: Radius.md)))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.s1) {
                Button(!hasPhoto ? title : LocalizedStringKey("photo.change")) { menu = true }
                    .font(.body.weight(.semibold))
                if jpeg != nil {
                    Button("photo.remove", role: .destructive) { jpeg = nil }
                        .font(.footnote)
                } else if existingPath != nil, let removeExisting {
                    Button("photo.remove", role: .destructive) { removeExisting() }
                        .font(.footnote)
                }
            }
            Spacer(minLength: 0)
        }
        .confirmationDialog(title, isPresented: $menu, titleVisibility: .visible) {
            if CameraCapture.hasCamera {
                Button("photo.take") { camera = true }
            }
            Button("control.employee.photoLibrary") { library = true }
            Button("action.cancel", role: .cancel) {}
        }
        .fullScreenCover(isPresented: $camera) {
            CameraCapture { captured in
                camera = false
                if let captured { jpeg = captured.jpeg }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $library) {
            CameraCapture(source: .photoLibrary) { captured in
                library = false
                if let captured { jpeg = captured.jpeg }
            }
        }
    }
}

// MARK: a new product, or editing one

/// Name, price, category, section and a photo; the product shows at once at the till, in the
/// day opening and on each worker's stock tab. With `editing` (the product's menu tile) the
/// same sheet is pre-filled: "שמירה" sends only what changed (`ProductPatchDiff`), sold out is
/// a switch, the photo can be replaced or removed, and "מחיקת מוצר" archives a product with
/// sales (deletes one never used) after a confirmation.
struct NewProductSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let products: ProductsModel
    /// Edit mode: the product's menu tile.
    var editing: MenuTileOut? = nil
    var done: (UUID) -> Void = { _ in }
    /// After a delete: the product's id and name, for the undo toast.
    var deleted: (UUID, String) -> Void = { _, _ in }
    @State private var draft: ProductDraft
    @State private var original: ProductDraft
    @State private var photo: Data?
    @State private var removedPhoto = false
    @State private var confirmDelete = false
    /// The full product sheet (descriptions, options, availability, stock, photos…).
    @State private var fullEditor = false

    init(
        products: ProductsModel, editing: MenuTileOut? = nil, done: @escaping (UUID) -> Void = { _ in },
        deleted: @escaping (UUID, String) -> Void = { _, _ in }
    ) {
        self.products = products
        self.editing = editing
        self.done = done
        self.deleted = deleted
        let start = editing.map { ProductDraft(tile: $0) } ?? ProductDraft()
        _draft = State(initialValue: start)
        _original = State(initialValue: start)
    }

    private var locale: String { AppLocale.current.rawValue }
    private var canSave: Bool { ProductPatchDiff.validate(draft) == nil && !products.busy }
    /// The business's categories (`GET /v1/shop/categories`), kept fresh by "ניהול קטגוריות".
    @State private var loadedCategories: [ShopCategoryOut]?
    private var categories: [ShopCategoryOut] {
        (loadedCategories ?? app.scope?.pos.catalog?.categories ?? [])
            .filter { $0.hidden != true || $0.id == draft.categoryId }
    }
    /// The photo the product has now, unless the owner removed it in this sheet.
    private var existingPhoto: String? { removedPhoto ? nil : editing?.photoUrl }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PhotoPickField(jpeg: $photo, circle: false, title: "control.product.addPhoto",
                                   existingPath: existingPhoto,
                                   removeExisting: editing == nil ? nil : { removedPhoto = true })
                }
                Section {
                    TextField("control.product.name", text: $draft.nameHe)
                        .textInputAutocapitalization(.words)
                    HStack {
                        TextField("control.product.price", text: $draft.priceText)
                            .keyboardType(.decimalPad)
                            .environment(\.layoutDirection, .leftToRight)
                            .multilineTextAlignment(AppLocale.current.isRTL ? .trailing : .leading)
                        Text(verbatim: "₪").foregroundStyle(BrandColor.inkMuted)
                    }
                    if !categories.isEmpty {
                        Picker("control.product.category", selection: $draft.categoryId) {
                            Text("control.product.noCategory").tag(UUID?.none)
                            ForEach(categories) { c in
                                Text(c.name(locale: locale)).tag(UUID?.some(c.id))
                            }
                        }
                    }
                    NavigationLink {
                        ProductCategoriesScreen { fresh in loadedCategories = CategoryLogic.sorted(fresh) }
                    } label: {
                        Label("control.categories.manage", systemImage: "tag")
                    }
                    if !products.sections.isEmpty {
                        Picker("control.product.section", selection: $draft.sectionId) {
                            Text("control.product.noSection").tag(UUID?.none)
                            ForEach(products.sections) { s in
                                Text(s.name(locale: locale)).tag(UUID?.some(s.id))
                            }
                        }
                    }
                } footer: {
                    if editing == nil { Text("control.product.hint") }
                }
                if editing != nil {
                    Section {
                        Toggle("menu.soldOut", isOn: $draft.soldOut)
                    } footer: {
                        Text("control.product.soldOutHint")
                    }
                    Section {
                        Button {
                            fullEditor = true
                        } label: {
                            Label("catalog.allDetails", systemImage: "slider.horizontal.3")
                        }
                        .disabled(products.busy)
                    } footer: {
                        Text("catalog.allDetailsHint")
                    }
                }
                if let problem = products.problem {
                    Section {
                        ProblemBanner(error: problem)
                        if problem.problem?.key == "product-in-combo", let detail = problem.problem?.detail, !detail.isEmpty {
                            Text(verbatim: detail).font(.footnote).foregroundStyle(BrandColor.inkMuted)
                        }
                    }
                }
                if let editing {
                    Section {
                        Button("control.product.delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                            .disabled(products.busy)
                    } footer: {
                        Text("control.product.deleteHint")
                    }
                    .confirmationDialog(Text("control.product.deleteTitle \(editing.name(locale: locale))"),
                                        isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("control.product.delete", role: .destructive) {
                            Task { await delete(editing) }
                        }
                        Button("action.cancel", role: .cancel) {}
                    } message: {
                        Text("control.product.deleteHint")
                    }
                }
            }
            .navigationTitle(Text(editing == nil ? LocalizedStringKey("control.product.new") : LocalizedStringKey("control.product.edit")))
            .sheet(isPresented: $fullEditor) {
                if let editing {
                    ProductEditorSheet(
                        productID: editing.id, initial: nil,
                        saved: { _ in
                            done(editing.id)
                            dismiss()
                        },
                        archived: { id in
                            deleted(id, editing.name(locale: locale))
                            dismiss()
                        })
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if products.busy {
                            ProgressView()
                        } else {
                            Text(editing == nil ? LocalizedStringKey("control.product.save") : LocalizedStringKey("action.save"))
                        }
                    }
                    .disabled(!canSave)
                }
            }
            .task {
                products.problem = nil
                if products.menu == nil { await products.loadMenu() }
                if loadedCategories == nil, let list = try? await app.api.send(API.listShopCategories()) {
                    loadedCategories = CategoryLogic.sorted(list)
                }
            }
        }
        .interactiveDismissDisabled(products.busy)
    }

    private func save() async {
        if let editing {
            if await products.update(editing.id, from: original, to: draft, newPhoto: photo, removePhoto: removedPhoto) {
                await app.scope?.productsChanged()
                done(editing.id)
                dismiss()
            }
            return
        }
        if let id = await products.create(nameHe: draft.nameHe, priceAgorot: ProductPrice.parse(draft.priceText),
                                          section: draft.sectionId, category: draft.categoryId, photo: photo) {
            await app.scope?.productsChanged()
            done(id)
            dismiss()
        }
    }

    private func delete(_ tile: MenuTileOut) async {
        if await products.delete(tile.id) {
            await app.scope?.productsChanged()
            deleted(tile.id, tile.name(locale: locale))
            dismiss()
        }
    }
}

// MARK: a new worker and the invite

/// Name, phone, stand(s), an optional photo, the role and the till PIN; then the invite step.
struct NewWorkerSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let model: EmployeesModel
    @State private var name = ""
    @State private var phone = ""
    @State private var gmail = ""
    @State private var stands: [BranchOut] = []
    @State private var chosen: Set<UUID> = []
    @State private var newStand = ""
    @State private var addingStand = false
    @State private var standsOpen = false
    @State private var bundle: InviteBundle = .stallEmployee
    @State private var pin = PinCode.random()
    @State private var photo: Data?
    @State private var created: ShopWorkerOut?

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && PinCode.isValid(pin) && !model.busy
    }

    var body: some View {
        NavigationStack {
            Group {
                if let created {
                    InviteStep(model: model, workerID: created.id, name: created.name,
                               phone: WorkerInvites.phone(phone), bundle: bundle, closes: true)
                } else {
                    form
                }
            }
        }
        .interactiveDismissDisabled(model.busy)
        .task {
            if let list = try? await app.api.send(API.listShopBranches()) {
                stands = list.filter { $0.active != false }
                if stands.count == 1, let only = stands.first { chosen = [only.id] }
            }
        }
    }

    private var form: some View {
        Form {
            Section {
                PhotoPickField(jpeg: $photo, circle: true, title: "control.worker.addPhoto")
            }
            Section {
                TextField("control.worker.name", text: $name)
                    .textContentType(.name)
                TextField("control.worker.phone", text: $phone)
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
                    .environment(\.layoutDirection, .leftToRight)
                    .multilineTextAlignment(AppLocale.current.isRTL ? .trailing : .leading)
            }
            Section {
                // Stands are optional: the owner can assign them later from the worker's screen.
                DisclosureGroup(isExpanded: $standsOpen) {
                    ForEach(stands) { b in
                        Toggle(isOn: Binding(
                            get: { chosen.contains(b.id) },
                            set: { on in if on { chosen.insert(b.id) } else { chosen.remove(b.id) } })) {
                            Text(b.name).lineLimit(1)
                        }
                    }
                    if addingStand {
                        HStack(spacing: Space.s2) {
                            TextField("control.worker.newStandName", text: $newStand)
                                .submitLabel(.done)
                            Button("control.worker.newStandAdd") {
                                Task {
                                    if let stand = await model.createStand(name: newStand) {
                                        stands.append(stand)
                                        chosen.insert(stand.id)
                                        newStand = ""
                                        addingStand = false
                                    }
                                }
                            }
                            .buttonStyle(.glassProminent)
                            .controlSize(.small)
                            .disabled(newStand.trimmingCharacters(in: .whitespaces).count < 2 || model.busy)
                        }
                    } else {
                        Button {
                            addingStand = true
                        } label: {
                            Label("control.worker.newStand", systemImage: "plus")
                        }
                    }
                } label: {
                    Text("control.worker.standsOptional")
                }
            } footer: {
                Text("control.worker.standsLater")
            }
            Section {
                TextField("control.worker.gmail", text: $gmail)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .environment(\.layoutDirection, .leftToRight)
                    .multilineTextAlignment(AppLocale.current.isRTL ? .trailing : .leading)
            } footer: {
                Text("control.worker.gmailHint")
            }
            Section {
                Picker("control.worker.role", selection: $bundle) {
                    ForEach(InviteBundle.allCases, id: \.self) { b in
                        Text(InviteCopy.bundle(b)).tag(b)
                    }
                }
                TextField("control.worker.pin", text: $pin)
                    .keyboardType(.numberPad)
                    .environment(\.layoutDirection, .leftToRight)
                    .multilineTextAlignment(AppLocale.current.isRTL ? .trailing : .leading)
                    .monospacedDigit()
            } footer: {
                Text("control.worker.pinHint")
            }
            if let problem = model.problem {
                Section { ProblemBanner(error: problem) }
            }
        }
        .navigationTitle(Text("control.worker.new"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("action.cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task {
                        created = await model.createWorker(
                            name: name, phone: WorkerInvites.phone(phone), branches: stands.map(\.id).filter(chosen.contains),
                            pin: pin, photo: photo,
                            googleEmail: gmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : gmail)
                    }
                } label: {
                    if model.busy { ProgressView() } else { Text("control.worker.save") }
                }
                .disabled(!canSave)
            }
        }
        .onAppear { model.problem = nil }
    }
}

/// The invite: the role, "send an SMS too", then the link to share (WhatsApp / Messages through
/// the share sheet, with the message written for them), copy it, or revoke it.
struct InviteStep: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fmt) private var fmt
    let model: EmployeesModel
    let workerID: UUID
    let name: String
    let phone: String?
    @State var bundle: InviteBundle = .stallEmployee
    var closes = true
    @State private var sendSms = true
    @State private var out: EmployeeInviteOut?
    @State private var copied = false

    var body: some View {
        Form {
            if let out {
                linkSections(out)
            } else {
                Section {
                    Label {
                        Text("control.invite.lead \(name)")
                    } icon: {
                        Image(systemName: "iphone.and.arrow.forward")
                    }
                    .foregroundStyle(BrandColor.ink)
                }
                Section {
                    Picker("control.worker.role", selection: $bundle) {
                        ForEach(InviteBundle.allCases, id: \.self) { b in
                            Text(InviteCopy.bundle(b)).tag(b)
                        }
                    }
                    Toggle("control.invite.sms", isOn: $sendSms)
                        .disabled(phone == nil)
                } footer: {
                    if phone == nil {
                        Text("control.invite.noPhone")
                    } else {
                        Text("control.invite.smsHint \(fmt.phone(phone))")
                    }
                }
                Section {
                    Button {
                        Task { out = await model.invite(workerID, phone: phone, bundle: bundle, sendSms: sendSms && phone != nil) }
                    } label: {
                        HStack {
                            if model.busy { ProgressView() }
                            Text("control.invite.create")
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(model.busy)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            if let problem = model.problem {
                Section { ProblemBanner(error: problem) }
            }
        }
        .navigationTitle(Text("control.invite.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: out == nil ? .cancellationAction : .confirmationAction) {
                Button(out == nil ? LocalizedStringKey("control.invite.later") : LocalizedStringKey("action.done")) { dismiss() }
            }
        }
        .onAppear {
            model.problem = nil
            sendSms = phone != nil
        }
        .sensoryFeedback(.success, trigger: copied)
    }

    @ViewBuilder
    private func linkSections(_ out: EmployeeInviteOut) -> some View {
        Section {
            Text(verbatim: out.url)
                .font(.footnote.monospaced())
                .foregroundStyle(BrandColor.ink)
                .lineLimit(2)
                .truncationMode(.middle)
                .environment(\.layoutDirection, .leftToRight)
                .textSelection(.enabled)
            if let url = URL(string: out.url) {
                ShareLink(item: url, message: Text(message(out))) {
                    Label("control.invite.share", systemImage: "square.and.arrow.up")
                }
            }
            Button {
                UIPasteboard.general.string = out.url
                copied = true
            } label: {
                Label(copied ? LocalizedStringKey("control.invite.copied") : LocalizedStringKey("control.invite.copy"),
                      systemImage: copied ? "checkmark" : "doc.on.doc")
            }
        } header: {
            Text("control.invite.ready \(name)")
        } footer: {
            VStack(alignment: .leading, spacing: Space.s1) {
                if out.smsSent { Text("control.invite.smsSent") }
                Text("control.invite.expires \(fmt.dateTime(out.expiresAt))")
            }
        }
        if !out.smsSent, phone != nil {
            Section {
                Button("control.invite.smsToo", systemImage: "message") {
                    Task {
                        if let again = await model.invite(workerID, phone: phone, bundle: bundle, sendSms: true) {
                            self.out = again
                        }
                    }
                }
                .disabled(model.busy)
            }
        }
        Section {
            Button("control.invite.revoke", role: .destructive) {
                Task {
                    if await model.revokeInvite(workerID) { dismiss() }
                }
            }
            .disabled(model.busy)
        }
    }

    /// The message written for the worker (Hebrew in Hebrew), with the link.
    private func message(_ out: EmployeeInviteOut) -> String {
        let business = app.theme.businessName.isEmpty ? (app.session.business?.name ?? "") : app.theme.businessName
        return String(localized: "control.invite.message \(name) \(business) \(out.url)")
    }
}

enum InviteCopy {
    static func bundle(_ b: InviteBundle) -> LocalizedStringResource {
        switch b {
        case .stallEmployee: "control.role.stallEmployee"
        case .shiftManager: "control.role.shiftManager"
        case .branchManager: "control.role.branchManager"
        case .finance: "control.role.finance"
        case .supply: "control.role.supply"
        case .manager: "control.role.manager"
        }
    }
}
