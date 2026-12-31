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
        VStack(alignment: .leading, spacing: Space.s3) {
        Map(initialPosition: .automatic, interactionModes: []) {
            ForEach(points) { p in
                Annotation(p.stand.name, coordinate: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lng), anchor: .center) {
                    Button { open(p.id) } label: { StandMapPin(stand: p.stand) }
                        .buttonStyle(.plain)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .frame(height: 300)
        .clipShape(.rect(cornerRadius: Radius.md))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("control.mapTitle"))
        WrapRow(spacing: Space.s4) {
            ForEach([StockStatus.good, .low, .urgent], id: \.self) { status in
                HStack(spacing: 6) {
                    Circle().fill(status.color).frame(width: 9, height: 9)
                    Text(status.label).font(.sans(13, relativeTo: .footnote)).foregroundStyle(BrandColor.inkMuted)
                }
            }
        }
        .accessibilityHidden(true)
        }
    }
}

/// A stand on the map (`.cc-pin`): the number left in a ring of its stock colour; its name is said
/// aloud and shows on the screen it opens.
struct StandMapPin: View {
    let stand: ControlStandOut

    var body: some View {
        Text(verbatim: StockLevel.showsFraction(left: stand.left, supplied: stand.supplied) ? String(stand.left) : "—")
            .font(.sansBold(13, relativeTo: .caption))
            .monospacedDigit()
            .foregroundStyle(BrandColor.ink)
            .frame(width: 30, height: 30)
            .background(stand.status == .urgent ? AnyShapeStyle(stand.status.color.opacity(0.12)) : AnyShapeStyle(.clear), in: .circle)
            .background(BrandColor.surfaceRaised, in: .circle)
            .overlay(Circle().strokeBorder(stand.status.color, lineWidth: 3))
            .dynamicTypeSize(...DynamicTypeSize.large)
            .frame(minWidth: 44, minHeight: 44)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: stand.name))
        .accessibilityValue(Text(stand.status.label))
        .accessibilityAddTraits(.isButton)
    }
}
