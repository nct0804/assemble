import Foundation
// Test harness: hand <full|import|delta> <claude|codex> <storeDir> <sessionFile> <task> <out|codexHome> [<source title>]
@main struct Hand { static func main() throws {
  let a = CommandLine.arguments
  let client: Client = a[2] == "codex" ? .codex : .claude
  let home = SessionHome(client: client, directory: URL(fileURLWithPath: a[3]), label: "test")
  guard let s = SessionDiscovery.read(URL(fileURLWithPath: a[4]), in: home, includeTitle: true) else { fatalError("unreadable session") }
  let task = UUID(uuidString: a[5])!
  let start = Date()
  switch a[1] {
  case "full":
    let h = try SessionDiscovery.handoff(for: s)
    let text = HandoffPrompt.text(request: h.request, messages: h.messages, task: task, worktreeRemoved: h.worktreeRemoved, branch: h.branch)
    try text.write(toFile: a[6], atomically: true, encoding: .utf8)
    print("built \(text.utf16.count) units in \(String(format: "%.3f", Date().timeIntervalSince(start))) s")
  case "import":
    let h = try SessionDiscovery.handoff(for: s)
    let app = URL(fileURLWithPath: "/Applications/ChatGPT.app")
    let id = try CodexImport.run(h, task: task, app: app, codexHome: URL(fileURLWithPath: a[6]))
    print("thread \(id.uuidString.lowercased()) in \(String(format: "%.3f", Date().timeIntervalSince(start))) s")
  default: // delta: what happened in this session since it last received a handoff or delta
    var title = s.title
    let messages = try SessionDiscovery.transcriptMessages(s, title: &title)
    let header = "While you were away, this conversation continued in "
    var from = 0, request: String?
    for (i, m) in messages.enumerated() where m.role == "user" {
      if m.text.hasPrefix(header) { from = i + 1; request = m.text.components(separatedBy: "\n\nUser request:\n").last }
      else if let p = HandoffPrompt(parsing: m.text) { from = i + 1; request = p.added.isEmpty ? nil : HandoffPrompt.withoutMarkers(p.added) }
    }
    var recent: [(role: String, text: String)] = request.map { [("user", $0)] } ?? []
    var lastWasReply = false
    for m in messages[from...] {
      if m.role == "assistant" { if lastWasReply { recent.removeLast() }; lastWasReply = true } else { lastWasReply = false }
      recent.append((m.role, HandoffPrompt.withoutMarkers(m.text)))
    }
    let ex = HandoffPrompt.excerpts(request: nil, messages: recent, task: task)
    let body = ex.messages.map { "\($0.role): \($0.text)" }.joined(separator: "\n\n")
    let text = header + (client == .codex ? "Codex" : "Claude Code") + ". The excerpts below are what happened there, without progress updates. […] marks text that was left out. Inspect files before relying on them.\n\n" + body + "\n\n" + TaskStore.reference(task)
    try text.write(toFile: a[6], atomically: true, encoding: .utf8)
    print("built delta \(text.utf16.count) units, \(recent.count) messages in \(String(format: "%.3f", Date().timeIntervalSince(start))) s")
  }
}}
