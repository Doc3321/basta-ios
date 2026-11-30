import SwiftUI
import VisionKit

/// The camera barcode/QR reader (VisionKit `DataScannerViewController`): EAN-13/8, UPC-E,
/// Code 128 and QR, the formats on product labels. Hands back the first code it recognizes;
/// when the handler doesn't know it (returns false) scanning resumes after a moment.
struct CodeScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Bool

    static var isAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128, .qr])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: true,
            isHighlightingEnabled: true)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {
        if !controller.isScanning { try? controller.startScanning() }
    }

    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        controller.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Bool
        private var done = false

        init(onCode: @escaping (String) -> Bool) { self.onCode = onCode }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in addedItems {
                if case .barcode(let code) = item, let payload = code.payloadStringValue {
                    done = true
                    dataScanner.stopScanning()
                    if !onCode(payload) {
                        Task { [weak self, weak dataScanner] in
                            try? await Task.sleep(for: .seconds(1.5))
                            self?.done = false
                            try? dataScanner?.startScanning()
                        }
                    }
                    return
                }
            }
        }
    }
}
