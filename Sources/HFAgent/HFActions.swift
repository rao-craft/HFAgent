//  WHAT: What each of hf's actions is, as Granite's declaration says it: built from the action enum the run switches on
//        (`HFAction`): whether it changes anything (`acts`), the fields it reads and cannot do without, what it makes,
//        the keys its answer gives always and sometimes, and the phases in which a call that names no action does it (the
//        run's own `HFRun.unnamed(in:)`).
//  PIN:  NO SECOND COPY (2026-12-06). Every value is read from a table the run's core keeps beside the run
//        (`HFAction+Declared`), which its tests hold every outcome to; Granite holds every answer to the declaration, so
//        a drift is refused in HFActionsTests before it ships.
//  PIN:  IT KNOWS NO TABLE (2026-12-06). It routes by the call, the folder's own link, the routes it keeps and the login's
//        namespaces, each read when the call is made; no table in its code is keyed by what a call says, so it declares
//        no `references`.

import GraniteAgents
import HFCore

/// hf's declared actions.
enum HFActions {
    /// One action for each the run does, in its order.
    static let all: [AgentAction] = HFAction.allCases.map(action)

    static func action(_ hf: HFAction) -> AgentAction {
        AgentAction(hf.rawValue, hf.acts ? .acts : .looks,
                    reads: hf.reads.map(\.rawValue), required: hf.required.map(\.rawValue),
                    gives: hf.gives.map(\.rawValue), mayGive: hf.mayGive.map(\.rawValue),
                    makes: hf.makes.map(\.rawValue),
                    defaultIn: HFMoment.allCases.filter { HFRun.unnamed(in: $0).contains(hf) }.compactMap { AgentPhase(rawValue: $0.rawValue) })
    }
}
