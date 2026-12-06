import Foundation

/// App Store screenshots (`scripts/capture-store-screenshots.sh` passes `-EponaStoreShots YES`):
/// the screens as they are, without the overlays that cover them (the big red alert, the
/// notifications primer, the rating card). Never set by anything else.
enum StoreShots {
    static var active: Bool { UserDefaults.standard.bool(forKey: "EponaStoreShots") }
}
