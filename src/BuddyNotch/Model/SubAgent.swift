import Foundation

/// A sub-agent an agent launched (Claude's Agent / Task tool), shown as a mini buddy beside its parent.
struct SubAgent: Equatable, Identifiable {
    let id: String              // the tool call's id
    let session: String         // the parent's session
    let agent: String           // the parent's agent ("claude")
    let title: String           // its description
    let kind: String            // subagent_type (Explore, Plan…)
    let background: Bool
    let since: Date
}

struct SubAgentEvent {
    enum Phase { case start, toolDone, stop }
    let session: String, agent: String, id: String, title: String, kind: String, background: Bool
    let phase: Phase
}
