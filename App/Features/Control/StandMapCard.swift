import EponaKit
import MapKit
import SwiftUI

/// The home's small stand map: MapKit on the stands' own points (`chain_branch_profiles`; never
/// the person's location), each stand a dot in its stock colour with the number left; a tap
/// opens the stand. The map is still (no pan or zoom) so the page scrolls through it.
struct StandMapCard: View {
    let points: [StandPoint]
    let open: (UUID) -> Void

    var body: some View {
        Map(initialPosition: .automatic, interactionModes: []) {
            ForEach(points) { p in
                Annotation(p.stand.name, coordinate: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lng), anchor: .bottom) {
                    Button { open(p.id) } label: { StandMapPin(stand: p.stand) }
                        .buttonStyle(.plain)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .frame(height: 168)
        .clipShape(.rect(cornerRadius: Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(BrandColor.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("control.mapTitle"))
    }
}

/// A stand on the map: its short name and the number left in a capsule, the dot in the stock
/// colour (the number and the name carry the meaning, the colour adds to it).
struct StandMapPin: View {
    let stand: ControlStandOut

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: Space.s1) {
                Circle().fill(stand.status.color).frame(width: 8, height: 8)
                Text(verbatim: StockLevel.showsFraction(left: stand.left, supplied: stand.supplied) ? String(stand.left) : "—")
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(BrandColor.ink)
            }
            Text(stand.name)
                .font(.caption2.weight(.medium))
                .foregroundStyle(BrandColor.inkMuted)
                .lineLimit(1)
                .frame(maxWidth: 88)
        }
        .padding(.horizontal, Space.s2)
        .padding(.vertical, Space.s1)
        .background(BrandColor.surfaceRaised, in: .rect(cornerRadius: Radius.sm))
        .overlay(RoundedRectangle(cornerRadius: Radius.sm).strokeBorder(stand.status.color.opacity(0.6), lineWidth: 1))
        .shadow(radius: 2, y: 1)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: stand.name))
        .accessibilityValue(Text(stand.status.label))
        .accessibilityAddTraits(.isButton)
    }
}
