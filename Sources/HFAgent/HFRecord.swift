import GraniteAgents

/// The agent's place in Granite's roster: an app that links this package finds the `hf` agent by this record, with
/// nothing listed by hand.
@used @section("__DATA_CONST,__granite")
let hfRecord: GraniteRoster.Record = { GraniteRoster.record(HFAgent.self) }
