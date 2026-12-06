import EponaKit
import StoreKit
import SwiftUI

/// Five stars as interactive glass buttons, filled up to the chosen one (RTL follows the layout).
struct StarPicker: View {
    @Binding var stars: Int
    var size: CGFloat = 30
    var onPick: (Int) -> Void = { _ in }

    var body: some View {
        GlassEffectContainer(spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                ForEach(1...5, id: \.self) { n in
                    Button {
                        stars = n
                        onPick(n)
                    } label: {
                        Image(systemName: n <= stars ? "star.fill" : "star")
                            .font(.system(size: size * 0.6, weight: .semibold))
                            .foregroundStyle(n <= stars ? BrandColor.gallop : BrandColor.inkMuted)
                            .frame(width: size + 14, height: size + 14)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.plain)
                    .glassEffect(n <= stars ? .regular.tint(BrandColor.gallopSoft).interactive() : .regular.interactive(),
                                 in: .circle)
                    .accessibilityIdentifier("rating.star.\(n)")
                    .accessibilityLabel(Text("rating.stars \(n)"))
                    .accessibilityAddTraits(n == stars ? .isSelected : [])
                }
            }
        }
        .sensoryFeedback(.selection, trigger: stars)
    }
}

/// The floating glass card at a good moment: the question and the stars, "לא עכשיו" to close.
/// It sits above the tab bar; sheets the screens present cover it until they close.
struct RatingCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stars = 0

    var body: some View {
        VStack(spacing: Space.s3) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text("rating.card.title")
                        .font(.headline)
                        .foregroundStyle(BrandColor.ink)
                    Text("rating.card.subtitle")
                        .font(.subheadline)
                        .foregroundStyle(BrandColor.inkMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button("rating.card.notNow", systemImage: "xmark") { app.rating.cardDismissed() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.small)
            }
            StarPicker(stars: $stars, size: 30) { picked in
                Task {
                    // Let the stars fill before the card goes.
                    try? await Task.sleep(for: .milliseconds(350))
                    app.rating.cardPicked(picked)
                }
            }
        }
        .padding(Space.s4)
        .frame(maxWidth: 440)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .padding(.horizontal, Space.s4)
        .padding(.bottom, sizeClass == .compact ? 76 : Space.s6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        .accessibilityElement(children: .contain)
    }
}

/// The full ask: the stars, and for 1-3 "what wasn't good?" with a text box. What's written stays
/// with us (the founder reads it); only 4-5 go on to the App Store's own prompt.
struct RatingSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let request: RatingPrompt.Request
    @State private var stars = 0
    @State private var comment = ""
    @State private var sending = false
    @State private var sent = false
    @State private var failed = false
    @FocusState private var writing: Bool

    private var low: Bool { AppRatingRules.asksWhatWasWrong(stars) }
    private var detents: Set<PresentationDetent> { low ? [.large] : [.medium, .large] }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Space.s6) {
                    if sent {
                        thanks
                    } else {
                        VStack(spacing: Space.s2) {
                            Image(systemName: "storefront")
                                .font(.system(size: 34, weight: .semibold))
                                .foregroundStyle(app.theme.accent)
                                .accessibilityHidden(true)
                            Text("rating.card.title")
                                .font(.title3.weight(.semibold))
                                .multilineTextAlignment(.center)
                                .foregroundStyle(BrandColor.ink)
                        }
                        StarPicker(stars: $stars, size: 36) { picked in
                            if !AppRatingRules.asksWhatWasWrong(picked) { Task { await send() } }
                        }
                        if low {
                            feedback
                                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        }
                        if failed {
                            Text("rating.sheet.failed")
                                .font(.footnote)
                                .foregroundStyle(BrandColor.danger)
                        }
                    }
                }
                .padding(Space.s6)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
                .animation(Motion.snappy(reduceMotion), value: stars)
                .animation(Motion.snappy(reduceMotion), value: sent)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Backdrop())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close", systemImage: "xmark") { close() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if low && !sent {
                    Button {
                        Task { await send() }
                    } label: {
                        Group {
                            if sending { ProgressView() } else { Text("rating.sheet.send") }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(sending)
                    .padding(.horizontal, Space.s6)
                    .padding(.bottom, Space.s3)
                }
            }
        }
        .presentationDetents(detents)
        .interactiveDismissDisabled(sending)
        .onAppear { stars = request.stars ?? 0 }
        .onChange(of: low) { _, isLow in if isLow { writing = true } }
    }

    private var feedback: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("rating.sheet.whatWasWrong")
                .font(.headline)
                .foregroundStyle(BrandColor.ink)
            TextField("rating.sheet.placeholder", text: $comment, axis: .vertical)
                .lineLimit(4...10)
                .focused($writing)
                .padding(Space.s3)
                .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.md))
                .overlay(RoundedRectangle(cornerRadius: Radius.md).stroke(BrandColor.line))
            Text("rating.sheet.privateNote")
                .font(.footnote)
                .foregroundStyle(BrandColor.inkMuted)
        }
    }

    private var thanks: some View {
        VStack(spacing: Space.s3) {
            Image(systemName: low ? "heart.text.square.fill" : "star.bubble.fill")
                .font(.system(size: 44))
                .foregroundStyle(low ? app.theme.accent : BrandColor.gallop)
                .symbolEffect(.bounce, value: sent)
                .accessibilityHidden(true)
            Text(low ? "rating.sheet.thanksLow" : "rating.sheet.thanks")
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(BrandColor.ink)
        }
        .padding(.top, Space.s8)
    }

    private func send() async {
        guard stars > 0, !sending else { return }
        sending = true
        failed = false
        let ok = await app.rating.submit(stars: stars, comment: low ? comment : nil, source: request.source)
        sending = false
        guard ok else {
            failed = true
            return
        }
        writing = false
        sent = true
        try? await Task.sleep(for: .seconds(low ? 1.6 : 0.9))
        dismiss()
    }

    /// Closing with stars picked keeps them (a 1-3 without words is still worth knowing); closing
    /// the automatic ask without any counts as "not now".
    private func close() {
        if !sent, stars > 0 {
            Task { await app.rating.submit(stars: stars, comment: low ? comment : nil, source: request.source) }
        } else if !sent, request.source == .auto {
            app.rating.cardDismissed()
        }
        dismiss()
    }
}

/// Mounts the floating cards and the rating sheet once at the root: the one-time "turn on
/// alerts" card first, the rating card after it; and opens the App Store's own review prompt
/// when an answer asked for it (after the sheet closed, so Apple's prompt has the window).
struct RatingHost: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.requestReview) private var requestReview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled = false

    private var primerShown: Bool { !StoreShots.active && settled && app.flags.businessAppPush && app.push.primerDue }

    func body(content: Content) -> some View {
        @Bindable var rating = app.rating
        content
            .overlay {
                if primerShown {
                    PushPrimerCard()
                } else if rating.cardShown && !StoreShots.active {
                    RatingCard()
                }
            }
            .animation(Motion.spring(reduceMotion), value: primerShown)
            .animation(Motion.spring(reduceMotion), value: rating.cardShown)
            .task {
                // Let the first screen load before anything floats over it.
                try? await Task.sleep(for: .seconds(3))
                settled = true
            }
            .sheet(item: $rating.request, onDismiss: openStoreIfDue) { request in
                RatingSheet(request: request)
            }
            .onChange(of: rating.storeReviewDue) { _, due in
                if due && rating.request == nil { openStoreIfDue() }
            }
    }

    private func openStoreIfDue() {
        guard app.rating.storeReviewDue else { return }
        app.rating.storeReviewDue = false
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            requestReview()
        }
    }
}

extension View {
    func ratingHost() -> some View { modifier(RatingHost()) }
}
