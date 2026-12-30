import Foundation
import Darwin

struct TPSSample {
    let rate: Double?
    let active: Bool
    let status: String
}

/// Poll from one background queue. No prompts, responses or file contents are retained.
final class CodexTelemetry {
    private let root: URL
    private var streams: [URL: Stream] = [:]
    private var nextScan = Date.distantPast
    private var accessible = false
    private let decoder = JSONDecoder()
    private let seconds = ISO8601DateFormatter()
    private let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    static var sessions: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let override = ProcessInfo.processInfo.environment["CODEX_HOME"]
        let config = override.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
        return (config ?? home.appendingPathComponent(".codex")).appendingPathComponent("sessions")
    }

    init(root: URL = CodexTelemetry.sessions) { self.root = root }

    func poll(now: Date = Date()) -> TPSSample {
        if now >= nextScan || nextScan.timeIntervalSince(now) > 60 { discover(now) }
        guard accessible else { return TPSSample(rate: nil, active: false, status: String(localized: "Cannot read Codex sessions")) }
        var active = false
        var newest: (date: Date, rate: Double, done: Bool)?
        for (url, stream) in streams {
            guard readChanges(url, stream) else { continue }
            if let date = stream.lastActivity, (0...90).contains(now.timeIntervalSince(date)) { active = true }
            let done = stream.lastActivity == nil
            // A short reply can start and finish between polls. Keep its last reading briefly.
            if let sample = stream.latest,
               (0...(done ? 4.0 : 24.0)).contains(now.timeIntervalSince(sample.date)),
               sample.date > (newest?.date ?? .distantPast) {
                newest = (sample.date, sample.rate, done)
            }
        }
        if let value = newest {
            let status = value.done && !active ? String(localized: "Finished") : String(localized: "Generating")
            return TPSSample(rate: value.rate, active: true, status: status)
        }
        return TPSSample(rate: nil, active: active, status: active ? String(localized: "Waiting for usage data") : String(localized: "Idle"))
    }

    // A resumed thread may still live in an old date folder. Only enumerate metadata,
    // and adapt the interval to keep polling inexpensive even with a large archive.
    private func discover(_ now: Date) {
        let started = ProcessInfo.processInfo.systemUptime
        let fm = FileManager.default
        var files: [(URL, TimeInterval)] = []
        accessible = fm.isReadableFile(atPath: root.path)
        let cutoff = now.timeIntervalSince1970 - 180
        if accessible, let paths = fm.enumerator(atPath: root.path) {
            let base = root.path + "/"
            for case let name as String in paths where name.hasSuffix(".jsonl") {
                let path = base + name
                var info = stat()
                guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { continue }
                let date = Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9
                if date > cutoff { files.append((URL(fileURLWithPath: path), date)) }
            }
        }
        var current: [URL: Stream] = [:]
        for (url, _) in files.sorted(by: { $0.1 > $1.1 }).prefix(12) {
            current[url] = streams[url] ?? Stream()
        }
        streams = current
        let duration = ProcessInfo.processInfo.systemUptime - started
        nextScan = now.addingTimeInterval(min(15, max(2, duration * 50)))
    }

    private func readChanges(_ url: URL, _ stream: Stream) -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return false }
        let inode = info.st_ino
        let size = UInt64(info.st_size)
        if stream.inode != inode || size < stream.size {
            stream.reset()
            stream.inode = inode
            stream.offset = 0
            stream.size = 0
        }
        guard size != stream.size else { return true }
        let limit: UInt64 = 256 * 1024
        let start = max(stream.offset, size > limit ? size - limit : 0)
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            try handle.seek(toOffset: start)
            guard let data = try handle.read(upToCount: Int(size - start)) else { return false }
            var skip = start != stream.offset
            var cursor = data.startIndex
            while let end = data[cursor...].firstIndex(of: 10) {
                if !skip {
                    let line = data[cursor..<end]
                    if line.range(of: Self.eventKey) != nil || line.range(of: Self.usageKey) != nil,
                       let record = try? decoder.decode(Record.self, from: line),
                       let date = fractional.date(from: record.timestamp) ?? seconds.date(from: record.timestamp) {
                        stream.ingest(record, at: date)
                    }
                }
                skip = false
                cursor = end + 1
            }
            // Leave an incomplete trailing record on disk until its newline arrives.
            if !skip { stream.offset = start + UInt64(cursor) }
            stream.size = start + UInt64(data.count)
            return true
        } catch { return false }
    }

    private static let eventKey = Data("\"event_msg\"".utf8)
    private static let usageKey = Data("\"token_usage_record\"".utf8)

    private struct Usage: Decodable {
        let output_tokens: Int
        let reasoning_output_tokens: Int?
    }
    private struct Record: Decodable {
        struct Payload: Decodable {
            struct Info: Decodable {
                let last_token_usage: Usage?
                let total_token_usage: Usage?
                let last_usage_includes_reasoning: Bool?
            }
            let type: String?
            let usage: Usage?
            let info: Info?
        }
        let timestamp: String
        let type: String
        let payload: Payload
    }

    private final class Stream {
        var inode: UInt64?
        var size: UInt64 = 0
        var offset: UInt64 = 0
        var lastActivity: Date?
        var latest: (date: Date, rate: Double)?
        var hasUsageRecords = false
        var previousTotal: Usage?
        var finished = false

        func reset() {
            lastActivity = nil
            latest = nil
            hasUsageRecords = false
            previousTotal = nil
            finished = false
        }

        func ingest(_ record: Record, at date: Date) {
            let payload = record.payload
            if record.type == "token_usage_record", let usage = payload.usage {
                hasUsageRecords = true
                finished = false
                measure(usage, date)
                lastActivity = date
                return
            }
            guard record.type == "event_msg" else { return }
            switch payload.type {
            case "task_started", "turn_started":
                reset()
                lastActivity = date
            case "task_complete", "turn_complete", "turn_aborted", "task_aborted":
                if payload.type?.hasSuffix("aborted") == true { latest = nil }
                finished = true
                lastActivity = nil
            case "token_count" where !finished:
                // Modern logs emit a duplicate token_count *after* the tool returns.
                // It marks the start of the next generation, without counting output twice.
                if !hasUsageRecords, let info = payload.info {
                    let total = info.total_token_usage
                    if let current = total, let prior = previousTotal, current.output_tokens >= 0, prior.output_tokens >= 0 {
                        let delta = current.output_tokens - prior.output_tokens
                        if delta == 0 { return }
                        let hidden = max(0, current.reasoning_output_tokens ?? 0) - max(0, prior.reasoning_output_tokens ?? 0)
                        if delta > 0 { measure(Usage(output_tokens: delta, reasoning_output_tokens: hidden), date) }
                    } else if let usage = info.last_token_usage {
                        measure(usage, date, includesReasoning: info.last_usage_includes_reasoning != false)
                    }
                    previousTotal = total
                }
                lastActivity = date
            default: break
            }
        }

        private func measure(_ usage: Usage, _ date: Date, includesReasoning: Bool = true) {
            guard let start = lastActivity else { return }
            let duration = date.timeIntervalSince(start)
            let hidden = includesReasoning ? max(0, usage.reasoning_output_tokens ?? 0) : 0
            guard (0.25...300).contains(duration), usage.output_tokens > hidden,
                  usage.output_tokens <= Int(Int32.max) else { return }
            latest = (date, Double(usage.output_tokens - hidden) / duration)
        }
    }
}
