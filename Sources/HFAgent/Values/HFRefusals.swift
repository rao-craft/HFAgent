import GraniteAgents
import HFCore

/// The agent's refusals as the answer standard counts them. `reach` (try again once the reason is gone) when the
/// login, the hub or the owner's storage stood in the way; `device` when this Mac lacks the CLI or has one too old;
/// `call` for everything the caller corrects: which owner, a branch where a commit is needed, a name that is taken,
/// an action made where nothing may change, an action that needs the person's own words.
extension HFError: AgentRefusing {
    public var refusal: AgentRefusal {
        switch kind {
        case .device: return AgentRefusal(.device, reasons)
        case .reach: return AgentRefusal(.reach, reasons)
        case .call: return AgentRefusal(.call, reasons)
        }
    }
}
