import Foundation

/// Takes what Claude Code tells its hooks, and passes it on to whoever has to know.
package struct HookReceiver {
    var record: SessionRecord
    /// Has another idea looked for after a compaction. Nil when that is turned off.
    var compacted: ((HookEvent) -> Void)?

    package func receive(_ message: Data) {
        // Claude Code starts one program for each thing it tells, in the order in which they happen, but on a busy Mac
        // a later one can get to work first.
        receive(message, at: RunningProgram.this?.start ?? Date(), from: RunningProgram.claudeCode)
    }

    /// `time` is when it has happened, and `process` is the ID of the one that tells it.
    func receive(_ message: Data, at time: Date, from process: Int32) {
        guard let event = HookEvent(json: message) else { return }
        record.record(event, at: time, in: process)
        if event.kind == .postCompact { compacted?(event) }
    }
}
