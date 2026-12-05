import Foundation

/// Which owner a call publishes to. Four places are asked in order, and the first that names one owner decides:
///
/// 1. the call itself (`owner`, or the owner in `repo`);
/// 2. the folder's own link: its git remote on huggingface.co, or its card naming the repository;
/// 3. the routes the agent keeps: where this folder went before, else the one owner everything kept went to;
/// 4. the namespace the person's other published repositories use.
///
/// A place that names two owners ends the search: the call is refused with both listed, and the caller names one.
/// Nothing here guesses between an organization and the person's own name.
public enum OwnerRouting {
    public static func route(called: String?, links: [FolderLink], routes: [Route], folder: String?, account: HFAccount,
                             published: () async throws -> [String: Int]) async throws -> HFRoute {
        if let called, !called.isEmpty { return HFRoute(owner: called, why: "the call names it") }
        let namespaces = account.namespaces
        // A folder cloned from someone else's repository links to a place the person cannot publish to: not a route.
        if let link = links.first(where: { namespaces.contains($0.repo.owner) }) { return HFRoute(owner: link.repo.owner, why: link.why) }

        let kept = routes.filter { namespaces.contains($0.owner) }
        if let folder {
            let here = unique(kept.filter { $0.folder == folder }.map(\.owner))
            if here.count == 1 { return HFRoute(owner: here[0], why: "this folder was published to \(here[0]) before (a kept route)") }
            if here.count > 1 {
                return HFRoute(owner: nil, why: "this folder was published to more than one owner before",
                               candidates: here.map { .init(owner: $0, why: "a kept route of this folder") })
            }
        }
        let owners = unique(kept.map(\.owner))
        if owners.count == 1 { return HFRoute(owner: owners[0], why: "every kept route goes to \(owners[0])") }
        if owners.count > 1 {
            return HFRoute(owner: nil, why: "kept routes go to more than one owner",
                           candidates: owners.map { owner in .init(owner: owner, why: "\(kept.filter { $0.owner == owner }.count) kept route(s)") })
        }

        if namespaces.count == 1 { return HFRoute(owner: account.user, why: "\(account.user) is the only namespace this login publishes to") }
        let counts = try await published()
        let used = namespaces.filter { (counts[$0] ?? 0) > 0 }
        if used.count == 1 { return HFRoute(owner: used[0], why: "\(used[0]) is where this login's other repositories are published (\(counts[used[0]] ?? 0))") }
        let left = used.isEmpty ? namespaces : used
        return HFRoute(owner: nil, why: used.isEmpty ? "no namespace of this login has published anything yet" : "more than one namespace of this login publishes",
                       candidates: left.map { .init(owner: $0, why: "\(counts[$0] ?? 0) published") })
    }

    static func unique(_ owners: [String]) -> [String] {
        var seen: [String] = []
        for owner in owners where !seen.contains(owner) { seen.append(owner) }
        return seen
    }

    /// The refusal a route with no owner is, for a call that must have one.
    public static func refusal(_ route: HFRoute) -> HFError {
        let listed = route.candidates.map { "\($0.owner) (\($0.why))" }.joined(separator: ", ")
        return .call("Which owner: \(route.why). The candidates are \(listed). Call again with `owner` set to one of them; ask the person if the turn does not say.")
    }
}
