import Foundation

extension API {
    // MARK: "דוכנים": the stands themselves (`shop/branches_router.py`, `shop:manage`)

    /// Every stand with the archived ones (deleted while they had history).
    public static func listShopBranchesWithArchived() -> Endpoint<[BranchOut]> {
        .init(.get, "/v1/shop/branches", query: [URLQueryItem(name: "include_archived", value: "true")])
    }
    /// Replaces every field: send the hours and position read back with the stand.
    public static func updateShopBranch(_ branch: UUID, _ body: BranchIn) -> Endpoint<BranchOut> {
        .json(.put, "/v1/shop/branches/\(id(branch))", body)
    }
    /// Deleted when it never sold; archived (closed, kept for the reports) when it has history.
    /// 409 `branch-default` for the main stand, `branch-last` for the last open one.
    public static func deleteShopBranch(_ branch: UUID) -> Endpoint<BranchDeleteOut> {
        .init(.delete, "/v1/shop/branches/\(id(branch))")
    }
    /// Back from the archive (open again).
    public static func restoreShopBranch(_ branch: UUID) -> Endpoint<BranchOut> {
        .init(.post, "/v1/shop/branches/\(id(branch))/restore")
    }
}
