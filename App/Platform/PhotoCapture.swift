import CoreLocation
import ImageIO
import SwiftUI
import UIKit

/// A photo taken in the app: JPEG bytes (longest side ≤ 2000 px) and when the camera took it
/// (EXIF DateTimeOriginal from the capture's metadata, read here before anything uploads it).
struct CapturedPhoto: Sendable, Equatable {
    let jpeg: Data
    let takenAt: Date?
    /// `camera` or `gallery` (payment proof records which).
    let source: String
}

/// The system camera (or, when the business allows it, the library) for one photo.
struct CameraCapture: UIViewControllerRepresentable {
    var source: UIImagePickerController.SourceType = .camera
    let done: (CapturedPhoto?) -> Void

    static var hasCamera: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(source) ? source : .photoLibrary
        if picker.sourceType == .camera { picker.cameraCaptureMode = .photo }
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    @MainActor
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (CapturedPhoto?) -> Void
        init(done: @escaping (CapturedPhoto?) -> Void) { self.done = done }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            guard let image = info[.originalImage] as? UIImage, let jpeg = PhotoEncoding.jpeg(image) else {
                done(nil)
                return
            }
            let metadata = info[.mediaMetadata] as? [String: Any]
            let camera = picker.sourceType == .camera
            done(CapturedPhoto(
                jpeg: jpeg,
                takenAt: PhotoEncoding.exifDate(metadata) ?? (camera ? Date() : nil),
                source: camera ? "camera" : "gallery"))
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}

enum PhotoEncoding {
    /// Scaled so the longest side is at most `maxSide`, JPEG at 0.8 (a confirmation screen stays
    /// readable, uploads stay small on a stand's mobile data).
    static func jpeg(_ image: UIImage, maxSide: CGFloat = 2000) -> Data? {
        let longest = max(image.size.width, image.size.height)
        let scale = longest > maxSide ? maxSide / longest : 1
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.8)
    }

    /// EXIF DateTimeOriginal ("2026:10:04 09:30:12", device local time, with the offset tag
    /// when present).
    static func exifDate(_ metadata: [String: Any]?) -> Date? {
        guard let exif = metadata?[kCGImagePropertyExifDictionary as String] as? [String: Any],
              let raw = exif[kCGImagePropertyExifDateTimeOriginal as String] as? String
        else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        if let offset = exif[kCGImagePropertyExifOffsetTimeOriginal as String] as? String {
            formatter.dateFormat = "yyyy:MM:dd HH:mm:ssZZZZZ"
            return formatter.date(from: raw + offset)
        }
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        formatter.timeZone = .current
        return formatter.date(from: raw)
    }
}

/// One location fix for one payment photo, only after the worker turned the switch on for it
/// (never continuous, never in the background). `NSLocationWhenInUseUsageDescription` explains it.
@MainActor
final class LocationOnce: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    }

    /// A fix, or nil when refused / unavailable within the timeout.
    func fix(timeout: Duration = .seconds(10)) async -> CLLocation? {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        if manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted { return nil }
        return await withCheckedContinuation { cont in
            continuation = cont
            manager.requestLocation()
            Task { [weak self] in
                try? await Task.sleep(for: timeout)
                self?.finish(nil)
            }
        }
    }

    private func finish(_ location: CLLocation?) {
        continuation?.resume(returning: location)
        continuation = nil
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let last = locations.last
        Task { @MainActor in self.finish(last) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        Task { @MainActor in self.finish(nil) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            if status == .denied || status == .restricted { self.finish(nil) }
            else if status == .authorizedWhenInUse || status == .authorizedAlways, self.continuation != nil { self.manager.requestLocation() }
        }
    }
}

/// A photo slot on a form: the local preview at once, real states (uploading, done, failed with
/// a retry), never a blank. Mirrors the web's `PendingPhotoTile`.
struct PhotoSlotView: View {
    let title: LocalizedStringKey
    let symbol: String
    let jpeg: Data?
    let uploading: Bool
    let done: Bool
    let failed: Bool
    let take: () -> Void
    var retry: (() -> Void)? = nil

    var body: some View {
        Button(action: take) {
            HStack(spacing: Space.s3) {
                ZStack {
                    RoundedRectangle(cornerRadius: Radius.md).fill(BrandColor.surfaceSunken)
                    if let jpeg, let image = UIImage(data: jpeg) {
                        Image(uiImage: image).resizable().scaledToFill()
                            .clipShape(.rect(cornerRadius: Radius.md))
                    } else {
                        Image(systemName: symbol).font(.title2).foregroundStyle(BrandColor.inkMuted)
                    }
                    if uploading { ProgressView().controlSize(.small) }
                }
                .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(BrandColor.ink)
                    Group {
                        if uploading {
                            Text("photo.uploading")
                        } else if failed {
                            Text("photo.failed").foregroundStyle(BrandColor.danger)
                        } else if done {
                            Label("photo.done", systemImage: "checkmark.circle.fill").foregroundStyle(BrandColor.success)
                        } else {
                            Text("photo.take")
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(BrandColor.inkMuted)
                }
                Spacer()
                if failed, let retry {
                    Button("action.retry", action: retry).buttonStyle(.glass).controlSize(.small)
                } else {
                    Image(systemName: jpeg == nil ? "camera" : "arrow.triangle.2.circlepath.camera")
                        .foregroundStyle(.tint)
                }
            }
            .frame(minHeight: 64)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}
