import Foundation

// Stands, the stall's week and the chain's configuration (WP3).

extension API {
    // MARK: the stands (`chain/router.py`, `shop/branches_router.py`)

    /// Every stand with its map point, hours, managers, and who can manage
    /// (`can_manage`, `members`). Archived stands are listed with `archived_at`.
    public static func listChainBranches() -> Endpoint<BranchesOut> { .init(.get, "/v1/chain/branches") }
    /// The built-in cities (a stand picked by city sits on its centre).
    public static func listChainCities() -> Endpoint<[CityOut]> { .init(.get, "/v1/chain/cities") }
    /// The stand's map point (city or coordinates), code and presence radius. Whole-chain
    /// managers only; 422 `coordinates-outside` outside Israel.
    public static func setChainBranchPlace(_ branch: UUID, _ body: BranchPlaceIn) -> Endpoint<ChainBranchOut> {
        .json(.put, "/v1/chain/branches/\(id(branch))/place", body)
    }
    /// Replaces the stand's managers (`shop:manage`).
    public static func setShopBranchManagers(_ branch: UUID, _ body: BranchManagersIn) -> Endpoint<BranchOut> {
        .json(.put, "/v1/shop/branches/\(id(branch))/managers", body)
    }

    // MARK: chain alerts and the demo chain

    public static func getChainAlertSettings() -> Endpoint<AlertSettingsIO> { .init(.get, "/v1/chain/alerts/settings") }
    public static func saveChainAlertSettings(_ body: AlertSettingsIO) -> Endpoint<AlertSettingsIO> {
        .json(.put, "/v1/chain/alerts/settings", body)
    }
    /// Runs the alert rules now (otherwise every five minutes).
    public static func runChainAlerts() -> Endpoint<AlertsOut> { .init(.post, "/v1/chain/alerts/run") }
    /// Refreshes the demo chain for today ("before a meeting").
    public static func resetChainDemo() -> Endpoint<DemoChainOut> { .init(.post, "/v1/chain/demo/reset") }
    /// Removes the demo chain.
    public static func removeChainDemo() -> Endpoint<NoContent> { .init(.delete, "/v1/chain/demo") }

    // MARK: the live board's drawer (`stall_ops`)

    public static func getStallStation(_ station: UUID) -> Endpoint<StationDetailOut> {
        .init(.get, "/v1/stall-ops/stations/\(id(station))")
    }

    // MARK: the stall's week (`stall/router.py`, `settings:manage`)

    /// Saves the whole week (replaces every slot); 409 when two slots overlap.
    public static func saveStallSchedule(_ body: ScheduleIn) -> Endpoint<StallSetupOut> {
        .json(.put, "/v1/stall/schedule", body)
    }
    public static func createStallPlace(_ body: PlaceIn) -> Endpoint<PlaceOut> { .json(.post, "/v1/stall/places", body) }
    public static func updateStallPlace(_ place: UUID, _ body: PlaceIn) -> Endpoint<PlaceOut> {
        .json(.put, "/v1/stall/places/\(id(place))", body)
    }
    /// Archives the place (its past openings keep their name).
    public static func deleteStallPlace(_ place: UUID) -> Endpoint<NoContent> { .init(.delete, "/v1/stall/places/\(id(place))") }
    public static func saveStallSettings(_ body: StallSettingsIn) -> Endpoint<StallSetupOut> {
        .json(.put, "/v1/stall/settings", body)
    }
}
