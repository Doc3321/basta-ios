import EponaKit
import SwiftUI

/// Signed out → sign-in; password done → second factor; signed in → the tabs for this person's
/// role. The lock and the app-switcher privacy cover sit above everything.
struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch app.session.phase {
            case .restoring:
                SplashView()
            case .signedOut:
                SignInView()
                    .transition(.opacity)
            case .secondFactor:
                SecondFactorView()
            case .setupSecondFactor:
                SetupSecondFactorView()
            case .signedIn:
                if let scope = app.scope {
                    MainTabView(scope: scope)
                        .id(scope.businessID)
                        .ratingHost()
                        .transition(.opacity)
                } else if app.session.business == nil && app.session.me != nil {
                    NoBusinessView()
                } else {
                    SplashView()
                }
            }
            if app.lock.locked && app.session.phase == .signedIn {
                LockView()
                    .transition(.opacity)
                    .zIndex(2)
            }
            if scenePhase != .active && app.session.phase == .signedIn {
                PrivacyCover()
                    .zIndex(3)
            }
        }
        .sheet(item: Binding(get: { app.authLink }, set: { app.authLink = $0 })) { link in
            AuthLinkSheet(link: link)
        }
        .animation(Motion.snappy(reduceMotion), value: app.session.phase)
        .animation(Motion.snappy(reduceMotion), value: app.lock.locked)
        .onChange(of: app.session.phase) { _, phase in
            if phase == .signedIn { Task { await app.didChangeBusiness() } }
            if phase == .signedOut { app.lock.reset() }
        }
        // The App Store review account: English and no Face ID lock (`ReviewAccount`).
        .onChange(of: ReviewKey(me: app.session.me, phase: app.session.phase), initial: true) { _, key in
            ReviewAccount.follow(key.me, signedOut: key.phase == .signedOut)
            app.lock.exempt = ReviewAccount.matches(key.me)
            if app.lock.exempt { app.lock.reset() }
        }
        .environment(\.locale, english ? Locale(identifier: "en") : Locale.current)
        .environment(\.layoutDirection, english ? .leftToRight : layoutDirection)
        .environment(\.fmt, english ? Fmt(locale: .en) : app.fmt)
    }

    @Environment(\.layoutDirection) private var layoutDirection

    /// Forced English while the review account is signed in (or kept from its last launch).
    private var english: Bool {
        ReviewAccount.matches(app.session.me)
            || (app.session.phase != .signedOut && app.session.me == nil && ReviewAccount.englishForced)
    }

    private struct ReviewKey: Equatable {
        let me: MeOut?
        let phase: SessionModel.Phase
    }
}

struct SplashView: View {
    var body: some View {
        ZStack {
            Backdrop()
            ProgressView()
                .controlSize(.large)
        }
    }
}

/// Hides numbers from the app switcher's snapshot.
struct PrivacyCover: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            if reduceTransparency {
                BrandColor.surface
            } else {
                Rectangle().fill(.regularMaterial)
            }
            Image(systemName: "lock.fill")
                .font(.largeTitle)
                .foregroundStyle(BrandColor.inkMuted)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct LockView: View {
    @Environment(AppModel.self) private var app
    @Environment(Theme.self) private var theme

    var body: some View {
        ZStack {
            Backdrop()
            VStack(spacing: Space.s6) {
                Spacer()
                if let path = theme.logoPath {
                    RemoteImage(path: path, size: 72)
                } else {
                    Image(systemName: "lock.shield")
                        .font(.system(size: 56))
                        .foregroundStyle(theme.accent)
                }
                Text("lock.title")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(BrandColor.ink)
                Spacer()
                Button {
                    Task { await app.lock.unlock(reason: String(localized: "lock.reason")) }
                } label: {
                    Label("lock.unlock", systemImage: AppLock.biometry == .faceID ? "faceid" : "touchid")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)
                .padding(.horizontal, Space.s6)
                .padding(.bottom, Space.s8)
            }
        }
        .task { await app.lock.unlock(reason: String(localized: "lock.reason")) }
    }
}


/// Signed in, but this account no longer belongs to any active business (removed, or the
/// business was suspended): say so, with a way out, instead of an endless splash.
private struct NoBusinessView: View {
    @Environment(AppModel.self) private var app
    @State private var busy = false

    var body: some View {
        VStack(spacing: Space.s4) {
            Image(systemName: "building.2.crop.circle")
                .font(.system(size: 48))
                .foregroundStyle(BrandColor.inkMuted)
            Text("root.noBusiness.title").font(.title3.weight(.semibold))
            Text("root.noBusiness.body")
                .multilineTextAlignment(.center)
                .foregroundStyle(BrandColor.inkMuted)
            Button {
                Task {
                    busy = true
                    await app.start()
                    busy = false
                }
            } label: {
                Text("root.noBusiness.retry").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .disabled(busy)
            Button(role: .destructive) {
                Task { await app.signOut() }
            } label: {
                Text("root.noBusiness.signOut").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
        }
        .padding(Space.s6)
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Backdrop())
    }
}
