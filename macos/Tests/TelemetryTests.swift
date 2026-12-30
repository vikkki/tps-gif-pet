import Foundation

@main
struct TelemetryTests {
    static func main() throws {
        if CommandLine.arguments.contains("--live") {
            let reader = CodexTelemetry()
            let start = Date()
            let sample = reader.poll()
            print("Codex", sample.status, sample.rate.map { String(format: "%.1f tok/s", $0) } ?? "—",
                  String(format: "(%.0f ms)", Date().timeIntervalSince(start) * 1000))
            return
        }
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let directory = root.appendingPathComponent("2020/01/01")
        let a = directory.appendingPathComponent("a.jsonl")
        let b = directory.appendingPathComponent("b.jsonl")
        let start = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970))
        func at(_ t: Int) -> Date { start.addingTimeInterval(Double(t)) }
        let clock = ISO8601DateFormatter()
        clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func record(_ t: Int, _ kind: String, _ fields: [String: Any] = [:]) throws -> Data {
            var payload = fields
            if kind != "usage" { payload["type"] = kind }
            let row: [String: Any] = ["timestamp": clock.string(from: at(t)),
                                      "type": kind == "usage" ? "token_usage_record" : "event_msg",
                                      "payload": payload]
            var data = try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys])
            data.append(10)
            return data
        }
        func usage(_ t: Int, _ output: Int, _ reasoning: Int = 0) throws -> Data {
            try record(t, "usage", ["usage": ["output_tokens": output, "reasoning_output_tokens": reasoning]])
        }
        func count(_ t: Int, _ output: Int, _ total: Int) throws -> Data {
            try record(t, "token_count", ["info": ["last_token_usage": ["output_tokens": output],
                                                    "total_token_usage": ["output_tokens": total]]])
        }
        func append(_ data: Data, to url: URL = a) throws {
            let file = try FileHandle(forWritingTo: url)
            defer { try? file.close() }
            try file.seekToEnd()
            try file.write(contentsOf: data)
        }
        let reader = CodexTelemetry(root: root)
        func poll(_ t: Int) -> TPSSample { reader.poll(now: at(t)) }
        precondition(!poll(0).active)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        // The initial tail starts halfway through a large non-telemetry event.
        try (Data(repeating: 65, count: 400000) + Data("\ninvalid\n".utf8) + record(2, "task_started")).write(to: a)
        precondition(poll(3).active && poll(3).rate == nil)
        let first = try usage(6, 160, 40)
        try append(first.dropLast(5))
        precondition(poll(6).rate == nil)
        try append(first.suffix(5))
        precondition(poll(6).rate == 30)
        // Duplicate follows an eight-second tool wait. It starts the next measurement.
        try append(count(14, 160, 160))
        precondition(poll(14).rate == 30)
        try append(usage(16, 150))
        precondition(poll(16).rate == 75)
        try (record(17, "task_started") + count(20, 60, 90)).write(to: b)
        precondition(poll(20).rate == 20)
        try append(count(21, 60, 90) + count(23, 99, 120), to: b)
        precondition(poll(23).rate == 10)
        try append(record(24, "turn_aborted"), to: b)
        precondition(poll(24).rate == 75)
        try append(usage(26, 100) + record(26, "task_complete"))
        precondition(poll(26).rate == 10)
        precondition(!poll(31).active && poll(31).rate == nil)
        try (record(32, "task_started") + usage(35, 150)).write(to: a, options: .atomic)
        precondition(poll(35).rate == 50)
        precondition(poll(60).active && poll(60).rate == nil)
        precondition(!poll(126).active)
        print("Telemetry tests passed")
    }
}
