// Recast — a simple macOS video & audio converter.
// Converts video to HAP (.mov) and audio to clean 16-bit WAV using a bundled FFmpeg.
// Copyright (C) 2026 Junaid Paramberi
//
// This program is free software: you can redistribute it and/or modify it under the terms of the
// GNU General Public License as published by the Free Software Foundation, either version 3 of the
// License, or (at your option) any later version. See the LICENSE file for details.
// Originals are never changed; results go in a new folder (or file) next to each source or in a chosen folder.
import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Helpers

let mediaExtensions: Set<String> = ["mov", "mp4", "m4v", "mxf", "avi", "mkv", "webm", "mpg", "mpeg",
                                    "wav", "aif", "aiff", "mp3", "m4a", "aac", "flac"]

func runCapture(_ exe: String, _ args: [String]) -> (status: Int32, output: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    p.standardInput = FileHandle.nullDevice
    do { try p.run() } catch { return (-1, error.localizedDescription) }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: data, as: UTF8.self))
}

func parseDuration(_ s: String) -> Double {
    guard let r = s.range(of: #"Duration: \d+:\d+:\d+(\.\d+)?"#, options: .regularExpression) else { return 0 }
    let parts = s[r].dropFirst(10).split(separator: ":")
    guard parts.count == 3, let h = Double(parts[0]), let m = Double(parts[1]), let sec = Double(parts[2]) else { return 0 }
    return h * 3600 + m * 60 + sec
}

func uniqueURL(_ u: URL) -> URL {
    let fm = FileManager.default
    if !fm.fileExists(atPath: u.path) { return u }
    let base = u.deletingPathExtension().lastPathComponent
    let ext = u.pathExtension
    let dir = u.deletingLastPathComponent()
    var n = 2
    while true {
        let c = dir.appendingPathComponent("\(base) \(n).\(ext)")
        if !fm.fileExists(atPath: c.path) { return c }
        n += 1
    }
}

final class DataBox: @unchecked Sendable { var data = Data() }

// MARK: - Output presets

enum OutKind: Sendable { case video, audio }

struct Output: Sendable {
    let kind: OutKind
    let ext: String
    let label: String      // added after the name, e.g. " VIDEO"
    let trailer: String    // added at the end, e.g. " for d3"
    let codec: @Sendable (Settings) -> [String]
}

struct Preset: Sendable {
    let id: String
    let group: String
    let title: String
    let detail: String
    let folderTag: String  // subfolder ends with this, e.g. " d3"
    let usesHap: Bool
    let usesRate: Bool
    let outputs: [Output]

    var makesVideo: Bool { outputs.contains { $0.kind == .video } }
    var makesAudio: Bool { outputs.contains { $0.kind == .audio } }

    static let groups = ["Media servers (d3)", "Video", "Audio"]

    static func find(_ id: String) -> Preset { all.first { $0.id == id } ?? all[0] }

    static let all: [Preset] = {
        let even = "pad=ceil(iw/2)*2:ceil(ih/2)*2"
        let hapPad = "pad=ceil(iw/4)*4:ceil(ih/4)*4:0:0:black@0"
        let pcm16: @Sendable (Settings) -> [String] = { ["-c:a", "pcm_s16le", "-ar", String($0.sampleRate), "-ac", "2"] }
        let aac: [String] = ["-c:a", "aac", "-b:a", "256k"]
        let hap: @Sendable (Settings) -> [String] = { s in
            ["-vf", hapPad, "-c:v", "hap", "-format", s.hapFormat, "-compressor", "snappy"] + pcm16(s)
        }
        let h264: [String] = ["-vf", even, "-c:v", "libx264", "-preset", "medium", "-crf", "18", "-pix_fmt", "yuv420p"]
        let media = "Media servers (d3)"
        return [
            Preset(id: "hap_wav", group: media, title: "HAP .mov + WAV", detail: "HAP video and a separate 16-bit WAV",
                   folderTag: " d3", usesHap: true, usesRate: true, outputs: [
                    Output(kind: .video, ext: "mov", label: " VIDEO", trailer: "", codec: hap),
                    Output(kind: .audio, ext: "wav", label: " AUDIO", trailer: " for d3",
                           codec: { pcm16($0) + ["-fflags", "+bitexact"] })]),
            Preset(id: "hap", group: media, title: "HAP .mov", detail: "HAP video with audio inside",
                   folderTag: " d3", usesHap: true, usesRate: true, outputs: [
                    Output(kind: .video, ext: "mov", label: " VIDEO", trailer: "", codec: hap)]),
            Preset(id: "wav_d3", group: media, title: "WAV for d3 (16-bit)", detail: "Fixes WAVs that show as “bad file”",
                   folderTag: " d3", usesHap: false, usesRate: true, outputs: [
                    Output(kind: .audio, ext: "wav", label: " AUDIO", trailer: " for d3",
                           codec: { pcm16($0) + ["-fflags", "+bitexact"] })]),

            Preset(id: "mp4_h264", group: "Video", title: "MP4 · H.264", detail: "Plays everywhere",
                   folderTag: " converted", usesHap: false, usesRate: false, outputs: [
                    Output(kind: .video, ext: "mp4", label: "", trailer: "",
                           codec: { _ in h264 + aac + ["-movflags", "+faststart"] })]),
            Preset(id: "mp4_h265", group: "Video", title: "MP4 · H.265 (HEVC)", detail: "Smaller files, same quality",
                   folderTag: " converted", usesHap: false, usesRate: false, outputs: [
                    Output(kind: .video, ext: "mp4", label: "", trailer: "",
                           codec: { _ in ["-vf", even, "-c:v", "libx265", "-preset", "medium", "-crf", "22",
                                          "-pix_fmt", "yuv420p", "-tag:v", "hvc1"] + aac + ["-movflags", "+faststart"] })]),
            Preset(id: "mov_h264", group: "Video", title: "MOV · H.264", detail: "QuickTime, plays everywhere",
                   folderTag: " converted", usesHap: false, usesRate: false, outputs: [
                    Output(kind: .video, ext: "mov", label: "", trailer: "", codec: { _ in h264 + aac })]),
            Preset(id: "mov_prores422", group: "Video", title: "MOV · ProRes 422 HQ", detail: "For editing, large files",
                   folderTag: " converted", usesHap: false, usesRate: true, outputs: [
                    Output(kind: .video, ext: "mov", label: "", trailer: "",
                           codec: { s in ["-c:v", "prores_ks", "-profile:v", "3", "-pix_fmt", "yuv422p10le",
                                          "-vendor", "apl0"] + pcm16(s) })]),
            Preset(id: "mov_prores4444", group: "Video", title: "MOV · ProRes 4444 (alpha)", detail: "Keeps transparency",
                   folderTag: " converted", usesHap: false, usesRate: true, outputs: [
                    Output(kind: .video, ext: "mov", label: "", trailer: "",
                           codec: { s in ["-c:v", "prores_ks", "-profile:v", "4", "-pix_fmt", "yuva444p10le",
                                          "-vendor", "apl0"] + pcm16(s) })]),
            Preset(id: "avi", group: "Video", title: "AVI · MJPEG", detail: "For older players and systems",
                   folderTag: " converted", usesHap: false, usesRate: true, outputs: [
                    Output(kind: .video, ext: "avi", label: "", trailer: "",
                           codec: { s in ["-vf", even, "-c:v", "mjpeg", "-q:v", "2", "-pix_fmt", "yuvj420p"] + pcm16(s) })]),
            Preset(id: "mkv", group: "Video", title: "MKV · H.264", detail: "Matroska container",
                   folderTag: " converted", usesHap: false, usesRate: false, outputs: [
                    Output(kind: .video, ext: "mkv", label: "", trailer: "", codec: { _ in h264 + aac })]),
            Preset(id: "webm", group: "Video", title: "WebM · VP9", detail: "For websites",
                   folderTag: " converted", usesHap: false, usesRate: false, outputs: [
                    Output(kind: .video, ext: "webm", label: "", trailer: "",
                           codec: { _ in ["-vf", even, "-c:v", "libvpx-vp9", "-crf", "31", "-b:v", "0", "-row-mt", "1",
                                          "-pix_fmt", "yuv420p", "-c:a", "libopus", "-b:a", "160k"] })]),

            Preset(id: "wav16", group: "Audio", title: "WAV · 16-bit", detail: "Uncompressed, works everywhere",
                   folderTag: " converted", usesHap: false, usesRate: true, outputs: [
                    Output(kind: .audio, ext: "wav", label: "", trailer: "", codec: { pcm16($0) + ["-fflags", "+bitexact"] })]),
            Preset(id: "wav24", group: "Audio", title: "WAV · 24-bit", detail: "Uncompressed, studio quality",
                   folderTag: " converted", usesHap: false, usesRate: true, outputs: [
                    Output(kind: .audio, ext: "wav", label: "", trailer: "",
                           codec: { ["-c:a", "pcm_s24le", "-ar", String($0.sampleRate), "-ac", "2"] })]),
            Preset(id: "aiff", group: "Audio", title: "AIFF · 16-bit", detail: "Uncompressed, Apple format",
                   folderTag: " converted", usesHap: false, usesRate: true, outputs: [
                    Output(kind: .audio, ext: "aiff", label: "", trailer: "",
                           codec: { ["-c:a", "pcm_s16be", "-ar", String($0.sampleRate), "-ac", "2"] })]),
            Preset(id: "mp3", group: "Audio", title: "MP3 · 320 kbps", detail: "Small, plays everywhere",
                   folderTag: " converted", usesHap: false, usesRate: true, outputs: [
                    Output(kind: .audio, ext: "mp3", label: "", trailer: "",
                           codec: { ["-c:a", "libmp3lame", "-b:a", "320k", "-ar", String($0.sampleRate)] })]),
            Preset(id: "m4a", group: "Audio", title: "AAC · M4A 256 kbps", detail: "Small, great for Apple devices",
                   folderTag: " converted", usesHap: false, usesRate: true, outputs: [
                    Output(kind: .audio, ext: "m4a", label: "", trailer: "",
                           codec: { aac + ["-ar", String($0.sampleRate)] })]),
            Preset(id: "flac", group: "Audio", title: "FLAC · lossless", detail: "Smaller than WAV, same quality",
                   folderTag: " converted", usesHap: false, usesRate: true, outputs: [
                    Output(kind: .audio, ext: "flac", label: "", trailer: "",
                           codec: { ["-c:a", "flac", "-ar", String($0.sampleRate)] })]),
        ]
    }()
}

struct Settings {
    var sampleRate: Int
    var hapFormat: String
    var addDate: Bool
    var customName: String = ""
    var version: String = ""
    var outputDir: URL? = nil
    var subfolder: Bool = true
}

func cleanName(_ s: String) -> String {
    s.replacingOccurrences(of: "/", with: "-")
        .replacingOccurrences(of: ":", with: "-")
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

/// base = main name, suffix = " v3 24-12-26" style tags (may be empty)
func outputNames(original: String, index: Int, count: Int, settings: Settings) -> (base: String, suffix: String) {
    let custom = cleanName(settings.customName)
    let base: String
    if custom.isEmpty { base = original }
    else if count > 1 { base = custom + " " + String(format: "%02d", index + 1) }
    else { base = custom }
    var tags: [String] = []
    let v = cleanName(settings.version)
    if !v.isEmpty { tags.append(v) }
    if settings.addDate {
        let df = DateFormatter()
        df.dateFormat = "dd-MM-yy"
        tags.append(df.string(from: Date()))
    }
    return (base, tags.isEmpty ? "" : " " + tags.joined(separator: " "))
}

struct ConvertResult {
    var made: [String] = []
    var problems: [String] = []
    var folder: URL?
}

// MARK: - Converter (runs off the main thread)

final class Converter: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }

    func cancel() {
        lock.lock()
        cancelled = true
        process?.terminate()
        lock.unlock()
    }

    private func setProcess(_ p: Process?) { lock.lock(); process = p; lock.unlock() }

    func run(files: [URL], preset: Preset, ffmpeg ff: String, settings: Settings,
             progress: @escaping @Sendable (String?, String?) -> Void) -> ConvertResult {
        lock.lock(); cancelled = false; lock.unlock()
        var res = ConvertResult()
        let fm = FileManager.default

        for (i, src) in files.enumerated() {
            if isCancelled { res.problems.append("Cancelled before \(src.lastPathComponent)"); break }
            let file = src.lastPathComponent
            let name = src.deletingPathExtension().lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
            progress("\(i + 1)|\(file)", "0%")

            let probe = runCapture(ff, ["-hide_banner", "-i", src.path]).output
            let streams = probe.split(separator: "\n").filter { $0.contains("Stream #") }
            let hasVideo = streams.contains { $0.contains("Video:") && !$0.contains("attached pic") }
            let hasAudio = streams.contains { $0.contains("Audio:") }
            let duration = parseDuration(probe)

            if preset.makesVideo && !hasVideo { res.problems.append("\(file): has no video") }
            if preset.makesAudio && !hasAudio { res.problems.append("\(file): has no audio") }
            let todo = preset.outputs.filter { ($0.kind == .video && hasVideo) || ($0.kind == .audio && hasAudio) }
            if todo.isEmpty { continue }

            let names = outputNames(original: name, index: i, count: files.count, settings: settings)
            let parent = settings.outputDir ?? src.deletingLastPathComponent()
            let folder = settings.subfolder
                ? parent.appendingPathComponent("\(names.base)\(names.suffix)\(preset.folderTag)", isDirectory: true)
                : parent
            do { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
            catch { res.problems.append("\(file): can't make folder (\(error.localizedDescription))"); continue }

            var madeHere = false
            for (step, o) in todo.enumerated() {
                if isCancelled { break }
                let out = uniqueURL(folder.appendingPathComponent(
                    "\(names.base)\(o.label)\(names.suffix)\(o.trailer).\(o.ext)"))
                let maps = o.kind == .video
                    ? ["-map", "0:V:0", "-map", "0:a:0?"]
                    : ["-map", "0:a:0", "-vn", "-map_metadata", "-1"]
                let args = ["-nostdin", "-hide_banner", "-loglevel", "error", "-n", "-i", src.path]
                    + maps + o.codec(settings) + ["-progress", "pipe:1", "-nostats", out.path]
                if let err = encode(ff, args, out: out, duration: duration, step: step, steps: todo.count, progress: progress) {
                    res.problems.append("\(file) (.\(o.ext)): \(err)")
                } else {
                    res.made.append(out.lastPathComponent)
                    madeHere = true
                }
            }

            if madeHere { res.folder = folder }
            else if settings.subfolder, let items = try? fm.contentsOfDirectory(atPath: folder.path), items.isEmpty {
                try? fm.removeItem(at: folder)
            }
        }
        return res
    }

    private func encode(_ ff: String, _ args: [String], out: URL, duration: Double, step: Int, steps: Int,
                        progress: @escaping @Sendable (String?, String?) -> Void) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: ff)
        p.arguments = args
        let outPipe = Pipe()
        let errPipe = Pipe()
        p.standardOutput = outPipe
        p.standardError = errPipe
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return error.localizedDescription }
        setProcess(p)

        let errBox = DataBox()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            errBox.data = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        let handle = outPipe.fileHandleForReading
        var buffer = ""
        var lastPercent = -1
        while true {
            let d = handle.availableData
            if d.isEmpty { break }
            buffer += String(decoding: d, as: UTF8.self)
            while let r = buffer.range(of: "\n") {
                let line = String(buffer[buffer.startIndex..<r.lowerBound])
                buffer.removeSubrange(buffer.startIndex..<r.upperBound)
                if line.hasPrefix("out_time_us="), duration > 0, let us = Double(line.dropFirst(12)) {
                    let frac = min(max(us / 1_000_000 / duration, 0), 1)
                    let pct = Int(((Double(step) + frac) / Double(steps)) * 100)
                    if pct != lastPercent { lastPercent = pct; progress(nil, "\(pct)%") }
                }
            }
        }
        p.waitUntilExit()
        group.wait()
        setProcess(nil)

        if isCancelled {
            try? FileManager.default.removeItem(at: out)
            return "cancelled"
        }
        if p.terminationStatus != 0 {
            try? FileManager.default.removeItem(at: out)
            let text = String(decoding: errBox.data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let last = text.components(separatedBy: "\n").last ?? ""
            return last.isEmpty ? "FFmpeg stopped with error \(p.terminationStatus)" : last
        }
        return nil
    }
}

// MARK: - Menu items with closures

final class ClosureItem: NSMenuItem {
    private let handler: () -> Void
    init(_ title: String, enabled: Bool = true, _ handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        self.target = self
        self.isEnabled = enabled
    }
    required init(coder: NSCoder) { fatalError("not used") }
    @objc private func fire() { handler() }
}

func label(_ title: String) -> NSMenuItem {
    let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    i.isEnabled = false
    return i
}

// MARK: - File helpers

func collectMedia(_ urls: [URL]) -> [URL] {
    let fm = FileManager.default
    var out: [URL] = []
    func isMedia(_ u: URL) -> Bool {
        !u.lastPathComponent.hasPrefix(".") && mediaExtensions.contains(u.pathExtension.lowercased())
    }
    for u in urls {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: u.path, isDirectory: &isDir) else { continue }
        if isDir.boolValue {
            guard let en = fm.enumerator(at: u, includingPropertiesForKeys: [.isDirectoryKey],
                                         options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let f as URL in en {
                let dir = (try? f.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if dir {
                    let n = f.lastPathComponent
                    if n.hasSuffix(" d3") || n.hasSuffix(" converted") { en.skipDescendants() }
                    continue
                }
                if isMedia(f) { out.append(f) }
            }
        } else if isMedia(u) {
            out.append(u)
        }
    }
    return out.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
}

final class URLBox: @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []
    func append(_ u: URL) { lock.lock(); urls.append(u); lock.unlock() }
    var all: [URL] { lock.lock(); defer { lock.unlock() }; return urls }
}

func loadDroppedURLs(_ providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
    let box = URLBox()
    let group = DispatchGroup()
    for p in providers where p.canLoadObject(ofClass: URL.self) {
        group.enter()
        _ = p.loadObject(ofClass: URL.self) { url, _ in
            if let url = url { box.append(url) }
            group.leave()
        }
    }
    group.notify(queue: .main) {
        let urls = box.all
        Task { @MainActor in completion(urls) }
    }
}

// MARK: - Updates (GitHub Releases)

struct UpdateInfo {
    let version: String
    let notes: String
    let assetURL: URL
    let pageURL: URL

    var firstNote: String {
        for line in notes.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("- ") { return String(t.dropFirst(2)) }
        }
        return ""
    }
}

enum Updater {
    static let repo = "JunaidParamberi/recast"

    static var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0.0.0"
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            s.trimmingCharacters(in: CharacterSet(charactersIn: "vV")).split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
        }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0
            let q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    static func fetchLatest() async -> UpdateInfo? {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { return nil }
        var req = URLRequest(url: url)
        req.setValue("Recast-Updater", forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 15
        guard let result = try? await URLSession.shared.data(for: req) else { return nil }
        let (data, response) = result
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let tag = json["tag_name"] as? String else { return nil }
        let assets = json["assets"] as? [[String: Any]] ?? []
        guard let asset = assets.first(where: { ($0["name"] as? String) == "Recast.zip" }),
              let link = asset["browser_download_url"] as? String,
              let download = URL(string: link) else { return nil }
        let page = (json["html_url"] as? String).flatMap { URL(string: $0) }
            ?? URL(string: "https://github.com/\(repo)/releases")!
        let version = String(tag.drop(while: { $0 == "v" || $0 == "V" }))
        return UpdateInfo(version: version, notes: json["body"] as? String ?? "", assetURL: download, pageURL: page)
    }
}

// MARK: - Model

enum Phase: Equatable { case idle, working, done }

@MainActor
final class AppModel: ObservableObject {
    @Published var presetID: String { didSet { UserDefaults.standard.set(presetID, forKey: "preset") } }
    @Published var sampleRate: Int { didSet { UserDefaults.standard.set(sampleRate, forKey: "sampleRate") } }
    @Published var hapFormat: String { didSet { UserDefaults.standard.set(hapFormat, forKey: "hapFormat") } }
    @Published var addDate: Bool { didSet { UserDefaults.standard.set(addDate, forKey: "addDate") } }
    @Published var subfolder: Bool { didSet { UserDefaults.standard.set(subfolder, forKey: "subfolder") } }
    @Published var useSaveFolder: Bool { didSet { UserDefaults.standard.set(useSaveFolder, forKey: "useSaveFolder") } }
    @Published var saveFolderPath: String? { didSet { UserDefaults.standard.set(saveFolderPath, forKey: "saveFolder") } }
    @Published var customName: String = ""
    @Published var version: String = ""

    @Published var phase: Phase = .idle { didSet { onUpdate?() } }
    @Published var percent: Double = 0 { didSet { onUpdate?() } }
    @Published var fileIndex: Int = 0
    @Published var fileCount: Int = 0
    @Published var currentFile: String = ""
    @Published var cancelling = false
    @Published var result = ConvertResult()
    @Published var lastFolder: URL?
    @Published var ffmpegPath: String?
    @Published var ffmpegHasHap = false
    @Published var update: UpdateInfo?
    @Published var updating = false
    @Published var updateMessage = ""

    let converter = Converter()
    var onUpdate: (() -> Void)?

    init() {
        let d = UserDefaults.standard
        let oldMode = ["hap_wav", "hap", "wav_d3"][min(max(d.integer(forKey: "mode"), 0), 2)]
        _presetID = Published(initialValue: d.string(forKey: "preset") ?? oldMode)
        let r = d.integer(forKey: "sampleRate")
        _sampleRate = Published(initialValue: r == 0 ? 48000 : r)
        _hapFormat = Published(initialValue: d.string(forKey: "hapFormat") ?? "hap")
        _addDate = Published(initialValue: d.bool(forKey: "addDate"))
        _subfolder = Published(initialValue: d.object(forKey: "subfolder") == nil ? true : d.bool(forKey: "subfolder"))
        _useSaveFolder = Published(initialValue: d.bool(forKey: "useSaveFolder"))
        _saveFolderPath = Published(initialValue: d.string(forKey: "saveFolder"))
        findFFmpeg()
    }

    var preset: Preset { Preset.find(presetID) }

    var overall: Double {
        guard fileCount > 0 else { return 0 }
        return min(1, (Double(max(fileIndex, 1) - 1) + percent / 100) / Double(fileCount))
    }

    var saveLabel: String {
        if useSaveFolder, let p = saveFolderPath { return (p as NSString).lastPathComponent }
        return "Next to the original file"
    }

    func settings() -> Settings {
        var out: URL? = nil
        if useSaveFolder, let p = saveFolderPath { out = URL(fileURLWithPath: p, isDirectory: true) }
        return Settings(sampleRate: sampleRate, hapFormat: hapFormat, addDate: addDate,
                        customName: customName, version: version, outputDir: out, subfolder: subfolder)
    }

    var previewLines: [String] {
        var s = settings()
        let custom = cleanName(s.customName)
        s.customName = ""
        let n = outputNames(original: custom.isEmpty ? "‹original name›" : custom, index: 0, count: 1, settings: s)
        var lines: [String] = []
        let place = s.outputDir.map { $0.lastPathComponent } ?? "‹next to original›"
        let p = preset
        lines.append(s.subfolder ? "\(place) / \(n.base)\(n.suffix)\(p.folderTag) /" : "\(place) /")
        for o in p.outputs { lines.append("    \(n.base)\(o.label)\(n.suffix)\(o.trailer).\(o.ext)") }
        return lines
    }

    // MARK: Actions

    func chooseFiles() {
        guard phase != .working else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose files to convert"
        panel.message = "Pick videos, audio or whole folders."
        panel.prompt = "Convert"
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.movie, .audio, .audiovisualContent]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        start(panel.urls)
    }

    func chooseSaveFolder() {
        let p = NSOpenPanel()
        p.canChooseFiles = false
        p.canChooseDirectories = true
        p.canCreateDirectories = true
        p.allowsMultipleSelection = false
        p.prompt = "Save Here"
        p.message = "Choose the folder where converted files will be saved."
        if let cur = saveFolderPath { p.directoryURL = URL(fileURLWithPath: cur, isDirectory: true) }
        NSApp.activate(ignoringOtherApps: true)
        if p.runModal() == .OK, let u = p.url {
            saveFolderPath = u.path
            useSaveFolder = true
        }
    }

    func revealLast() {
        if let f = lastFolder { NSWorkspace.shared.open(f) }
    }

    func reset() {
        phase = .idle
        percent = 0
    }

    func cancel() {
        cancelling = true
        converter.cancel()
    }

    func engineTapped() {
        findFFmpeg()
        if ffmpegPath == nil { showInstallHelp(hapOnly: false) }
        else if !ffmpegHasHap { showInstallHelp(hapOnly: true) }
        else { alert("Engine ready", "FFmpeg with HAP is ready:\n\(ffmpegPath ?? "")") }
    }

    func start(_ urls: [URL]) {
        guard phase != .working else { return }
        findFFmpeg()
        guard let ff = ffmpegPath else { showInstallHelp(hapOnly: false); return }
        let preset = self.preset
        if preset.usesHap && !ffmpegHasHap { showInstallHelp(hapOnly: true); return }
        let files = collectMedia(urls)
        if files.isEmpty {
            alert("Nothing to convert", "No video or audio files were found in what you dropped.")
            return
        }
        let settings = self.settings()
        if let out = settings.outputDir, !FileManager.default.fileExists(atPath: out.path) {
            alert("Save folder not found", "“\(out.path)” isn't available. Is the drive connected? Choose another folder under Save to.")
            return
        }

        cancelling = false
        fileCount = files.count
        fileIndex = 1
        currentFile = files[0].lastPathComponent
        percent = 0
        phase = .working

        let converter = self.converter
        let progress: @Sendable (String?, String?) -> Void = { [weak self] text, pct in
            Task { @MainActor in
                guard let self = self else { return }
                if let text = text, let bar = text.firstIndex(of: "|") {
                    self.fileIndex = Int(text[text.startIndex..<bar]) ?? self.fileIndex
                    self.currentFile = String(text[text.index(after: bar)...])
                }
                if let pct = pct, let v = Double(pct.replacingOccurrences(of: "%", with: "")) {
                    self.percent = v
                }
            }
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let r = converter.run(files: files, preset: preset, ffmpeg: ff, settings: settings, progress: progress)
            Task { @MainActor in self?.finish(r) }
        }
    }

    private func finish(_ r: ConvertResult) {
        result = r
        if let f = r.folder { lastFolder = f }
        cancelling = false
        percent = 100
        phase = .done
        if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
        NSSound(named: r.problems.isEmpty && !r.made.isEmpty ? "Glass" : "Basso")?.play()
    }

    // MARK: Updates

    func checkForUpdates(manual: Bool) {
        Task { @MainActor in
            let info = await Updater.fetchLatest()
            guard let info = info, Updater.isNewer(info.version, than: Updater.currentVersion) else {
                if manual { alert("You're up to date", "Recast \(Updater.currentVersion) is the latest version.") }
                return
            }
            if !manual && UserDefaults.standard.string(forKey: "skipVersion") == info.version { return }
            update = info
        }
    }

    func skipUpdate() {
        if let v = update?.version { UserDefaults.standard.set(v, forKey: "skipVersion") }
        update = nil
    }

    func laterUpdate() { update = nil }

    func installUpdate() {
        guard let info = update, !updating, phase != .working else { return }
        updating = true
        updateMessage = "Downloading Recast \(info.version)…"
        Task { @MainActor in
            do {
                let result = try await URLSession.shared.download(from: info.assetURL)
                updateMessage = "Installing…"
                let fm = FileManager.default
                let work = fm.temporaryDirectory.appendingPathComponent("RecastUpdate-\(UUID().uuidString)", isDirectory: true)
                try fm.createDirectory(at: work, withIntermediateDirectories: true)
                let zip = work.appendingPathComponent("Recast.zip")
                try fm.moveItem(at: result.0, to: zip)
                let unzip = runCapture("/usr/bin/ditto", ["-x", "-k", zip.path, work.path])
                let newApp = work.appendingPathComponent("Recast.app", isDirectory: true)
                guard unzip.status == 0, fm.fileExists(atPath: newApp.path) else {
                    throw NSError(domain: "Recast", code: 1,
                                  userInfo: [NSLocalizedDescriptionKey: "The downloaded update couldn't be opened."])
                }
                try relaunch(into: newApp, work: work)
            } catch {
                updating = false
                updateMessage = ""
                alert("Update didn't finish", "\(error.localizedDescription)\n\nThe download page will open so you can get the new version yourself.")
                NSWorkspace.shared.open(info.pageURL)
            }
        }
    }

    /// Quits Recast, swaps the app for the new version and opens it again.
    /// If macOS doesn't allow the swap, the new version is put in Downloads instead.
    private func relaunch(into newApp: URL, work: URL) throws {
        let current = Bundle.main.bundleURL.path
        let pid = ProcessInfo.processInfo.processIdentifier
        let script = """
        #!/bin/bash
        while kill -0 \(pid) 2>/dev/null; do sleep 0.3; done
        OLD="\(current)"
        NEW="\(newApp.path)"
        BAK="\(work.path)/Recast-previous.app"
        if mv "$OLD" "$BAK" 2>/dev/null && mv "$NEW" "$OLD" 2>/dev/null; then
          open "$OLD"
        else
          if [ -d "$BAK" ] && [ ! -d "$OLD" ]; then mv "$BAK" "$OLD"; fi
          DEST="$HOME/Downloads/Recast.app"
          rm -rf "$DEST" 2>/dev/null
          mv "$NEW" "$DEST" && open -R "$DEST"
          osascript -e 'display dialog "Recast couldn’t replace itself automatically. The new version is in your Downloads folder: drag it into Applications to finish updating." with title "Recast update" buttons {"OK"} default button 1'
        fi
        """
        let scriptURL = work.appendingPathComponent("update.sh")
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [scriptURL.path]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        NSApp.terminate(nil)
    }

    // MARK: FFmpeg

    func findFFmpeg() {
        let fm = FileManager.default
        var candidates: [String] = []
        if let res = Bundle.main.resourcePath {
            #if arch(arm64)
            candidates.append(res + "/ffmpeg-arm64")
            #else
            candidates.append(res + "/ffmpeg-x86_64")
            #endif
            candidates.append(res + "/ffmpeg")
        }
        for prefix in ["/opt/homebrew", "/usr/local"] {
            candidates.append(prefix + "/opt/ffmpeg-full/bin/ffmpeg")
            if let versions = try? fm.contentsOfDirectory(atPath: prefix + "/Cellar/ffmpeg-full") {
                for v in versions.sorted(by: >) { candidates.append("\(prefix)/Cellar/ffmpeg-full/\(v)/bin/ffmpeg") }
            }
        }
        candidates += ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"]
        var found: String?
        var hap = false
        var firstAny: String?
        for c in candidates where fm.isExecutableFile(atPath: c) {
            if firstAny == nil { firstAny = c }
            if runCapture(c, ["-hide_banner", "-encoders"]).output.contains("Vidvox Hap") {
                found = c
                hap = true
                break
            }
        }
        ffmpegPath = found ?? firstAny
        ffmpegHasHap = hap
    }

    func showInstallHelp(hapOnly: Bool) {
        let a = NSAlert()
        a.alertStyle = .warning
        a.messageText = hapOnly ? "The video engine can't make HAP" : "The video engine is missing"
        a.informativeText = "Recast normally includes its own FFmpeg. This copy seems incomplete — please get a fresh copy of Recast.\n\nAdvanced: installing FFmpeg with Homebrew (brew install ffmpeg-full) also works."
        a.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }

    func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }
}

// MARK: - Design

enum Brand {
    static var accent: Color { Color(red: 0.47, green: 0.30, blue: 0.95) }
    static var gradient: LinearGradient {
        LinearGradient(colors: [Color(red: 0.40, green: 0.25, blue: 0.93), Color(red: 0.88, green: 0.30, blue: 0.62)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }
}

struct SettingRow<Content: View>: View {
    let icon: String
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: icon).frame(width: 16)
                Text(title)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(.secondary)
            .frame(width: 88, alignment: .leading)
            content
        }
    }
}

struct EnginePill: View {
    let ok: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle().fill(ok ? Color.green : Color.orange).frame(width: 7, height: 7)
                Text(ok ? "Engine ready" : "Engine issue").font(.system(size: 11, weight: .medium))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.primary.opacity(0.06)))
        }
        .buttonStyle(.plain)
        .help(ok ? "FFmpeg with HAP is built in and ready" : "Click for details")
    }
}

struct ProgressRing: View {
    var progress: Double
    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.08), lineWidth: 9)
            Circle()
                .trim(from: 0, to: max(0.015, min(progress, 1)))
                .stroke(Brand.gradient, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.3), value: progress)
            Text("\(Int((progress * 100).rounded()))%")
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
    }
}

// MARK: - Update banner

struct UpdateBanner: View {
    let info: UpdateInfo
    let updating: Bool
    let message: String
    let install: () -> Void
    let skip: () -> Void
    let later: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Brand.gradient).frame(width: 34, height: 34)
                Image(systemName: "arrow.down")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Recast \(info.version) is available")
                    .font(.system(size: 13, weight: .semibold))
                Text(updating ? message : "You have \(Updater.currentVersion).  \(info.firstNote)")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 8)
            if updating {
                ProgressView().controlSize(.small)
            } else {
                Button("Skip This Version", action: skip)
                    .buttonStyle(.link)
                    .font(.system(size: 11))
                Button("Later", action: later)
                Button("Update Now", action: install)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Brand.accent.opacity(0.09)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Brand.accent.opacity(0.28)))
    }
}

// MARK: - Splash (every launch)

struct SplashView: View {
    @State private var appear = false
    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 128, height: 128)
                .shadow(color: Brand.accent.opacity(0.5), radius: 30, x: 0, y: 12)
                .scaleEffect(appear ? 1 : 0.85)
            Text("Recast")
                .font(.system(size: 34, weight: .bold, design: .rounded))
            Text("Video & audio converter")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
            ProgressView()
                .progressViewStyle(.linear)
                .frame(width: 200)
                .padding(.top, 8)
            Text("Loading video engine…")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(appear ? 1 : 0)
        .onAppear { withAnimation(.easeOut(duration: 0.5)) { appear = true } }
    }
}

// MARK: - Welcome (first launch)

struct FeatureRow: View {
    let icon: String
    let title: String
    let text: String
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Brand.gradient)
                    .frame(width: 38, height: 38)
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(text).font(.system(size: 12)).foregroundColor(.secondary)
            }
        }
        .frame(width: 360, alignment: .leading)
    }
}

struct WelcomeView: View {
    let done: () -> Void
    @State private var appear = false
    var body: some View {
        VStack(spacing: 26) {
            Spacer()
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 112, height: 112)
                .shadow(color: Brand.accent.opacity(0.45), radius: 26, x: 0, y: 10)
                .scaleEffect(appear ? 1 : 0.7)
                .rotationEffect(.degrees(appear ? 0 : -8))
            VStack(spacing: 8) {
                Text("Welcome to Recast")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                Text("Convert any video or audio into the\nformat you need — in one drop.")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            .opacity(appear ? 1 : 0)
            .offset(y: appear ? 0 : 12)
            VStack(alignment: .leading, spacing: 16) {
                FeatureRow(icon: "arrow.down.doc", title: "Drop files or whole folders",
                           text: "MOV, MP4, WAV, MP3 and more.")
                FeatureRow(icon: "film", title: "Every common format",
                           text: "HAP, ProRes, MP4, MOV, AVI, WebM, WAV, MP3, FLAC…")
                FeatureRow(icon: "folder.badge.gearshape", title: "Your names, your folders",
                           text: "Add a version and date, save anywhere.")
                FeatureRow(icon: "lock.shield", title: "Originals stay untouched",
                           text: "Nothing to install — the engine is built in.")
            }
            .padding(.vertical, 4)
            .opacity(appear ? 1 : 0)
            .offset(y: appear ? 0 : 18)
            Button(action: done) {
                Text("Get Started").font(.system(size: 14, weight: .semibold)).frame(width: 220)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .opacity(appear ? 1 : 0)
            Spacer()
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.75).delay(0.1)) { appear = true }
        }
    }
}

// MARK: - Main view

struct ContentView: View {
    @ObservedObject var model: AppModel
    @State private var targeted = false
    @State private var shown = false
    @AppStorage("welcomed6") private var welcomed = false
    @State private var loading = true

    var body: some View {
        ZStack {
            if loading {
                SplashView()
                    .transition(.opacity)
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                            withAnimation(.easeInOut(duration: 0.4)) { loading = false }
                        }
                    }
            } else if welcomed {
                mainView
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else {
                WelcomeView {
                    withAnimation(.easeInOut(duration: 0.35)) { welcomed = true }
                }
                .transition(.opacity)
            }
        }
        .frame(minWidth: 560, minHeight: 760)
        .tint(Brand.accent)
    }

    private var mainView: some View {
        VStack(spacing: 16) {
            header
            if let u = model.update {
                UpdateBanner(info: u, updating: model.updating, message: model.updateMessage,
                             install: { model.installUpdate() },
                             skip: { withAnimation { model.skipUpdate() } },
                             later: { withAnimation { model.laterUpdate() } })
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            HStack(spacing: 10) {
                Text("Convert to")
                    .font(.system(size: 13, weight: .semibold))
                Picker("", selection: $model.presetID) {
                    ForEach(Preset.groups, id: \.self) { g in
                        Section(g) {
                            ForEach(Preset.all.filter { $0.group == g }, id: \.id) { p in
                                Text(p.title).tag(p.id)
                            }
                        }
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 250)
                Text(model.preset.detail)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .disabled(model.phase == .working)
            dropArea
            settingsCard
            footer
        }
        .padding(.horizontal, 26)
        .padding(.top, 34)
        .padding(.bottom, 18)
        .opacity(shown ? 1 : 0)
        .offset(y: shown ? 0 : 10)
        .onAppear {
            withAnimation(.easeOut(duration: 0.45)) { shown = true }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text("Recast")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                Text("Convert video and audio to HAP, MP4, MOV, WAV, MP3 and more")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            Spacer()
            EnginePill(ok: model.ffmpegHasHap) { model.engineTapped() }
        }
    }

    private var dropArea: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(targeted ? Brand.accent.opacity(0.12) : Color.primary.opacity(0.035))
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(targeted ? Brand.accent : Color.primary.opacity(0.16),
                              style: StrokeStyle(lineWidth: targeted ? 2 : 1.5, dash: model.phase == .idle ? [7, 6] : []))
            switch model.phase {
            case .idle: idleView
            case .working: workingView
            case .done: doneView
            }
        }
        .frame(maxWidth: .infinity, minHeight: 230)
        .contentShape(Rectangle())
        .onTapGesture { if model.phase == .idle { model.chooseFiles() } }
        .onDrop(of: [UTType.fileURL], isTargeted: $targeted) { providers in
            guard model.phase != .working else { return false }
            loadDroppedURLs(providers) { urls in model.start(urls) }
            return true
        }
        .animation(.easeInOut(duration: 0.18), value: targeted)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: model.phase)
    }

    private var idleView: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle().fill(Brand.gradient).frame(width: 64, height: 64).opacity(targeted ? 1 : 0.9)
                Image(systemName: targeted ? "arrow.down" : "plus")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundColor(.white)
            }
            .scaleEffect(targeted ? 1.08 : 1)
            Text(targeted ? "Release to convert" : "Drop videos, audio or folders")
                .font(.system(size: 16, weight: .semibold))
            Text("or click to choose files  ·  makes \(model.preset.title)")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
        }
        .padding()
    }

    private var workingView: some View {
        VStack(spacing: 14) {
            ProgressRing(progress: model.overall)
                .frame(width: 92, height: 92)
            VStack(spacing: 4) {
                Text(model.cancelling ? "Cancelling…" :
                     (model.fileCount > 1 ? "Converting \(model.fileIndex) of \(model.fileCount)" : "Converting"))
                    .font(.system(size: 15, weight: .semibold))
                Text(model.currentFile)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 420)
            }
            Button("Cancel") { model.cancel() }
                .disabled(model.cancelling)
        }
        .padding()
    }

    private var doneView: some View {
        let r = model.result
        let nothing = r.made.isEmpty
        let clean = r.problems.isEmpty
        return VStack(spacing: 12) {
            Image(systemName: nothing ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 46))
                .foregroundColor(nothing ? .orange : (clean ? .green : .orange))
            Text(nothing ? "Nothing was converted" : "\(r.made.count) file\(r.made.count == 1 ? "" : "s") ready")
                .font(.system(size: 17, weight: .semibold))
            if !r.problems.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(r.problems.prefix(4).enumerated()), id: \.offset) { _, p in
                        Text("• " + p)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .frame(maxWidth: 440)
            }
            HStack(spacing: 10) {
                if !nothing && model.lastFolder != nil {
                    Button { model.revealLast() } label: {
                        Label("Show in Finder", systemImage: "folder")
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }
                Button("Convert more") { model.reset() }
            }
        }
        .padding()
    }

    private var settingsCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                SettingRow(icon: "textformat", title: "Name") {
                    HStack(spacing: 8) {
                        TextField("Same as the original", text: $model.customName)
                            .textFieldStyle(.roundedBorder)
                        TextField("Version", text: $model.version)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 84)
                        Toggle("Date", isOn: $model.addDate)
                            .toggleStyle(.checkbox)
                    }
                }
                Divider()
                SettingRow(icon: "folder", title: "Save to") {
                    HStack(spacing: 8) {
                        Menu {
                            Button("Next to the original file") { model.useSaveFolder = false }
                            if let p = model.saveFolderPath {
                                Button((p as NSString).abbreviatingWithTildeInPath) { model.useSaveFolder = true }
                            }
                            Divider()
                            Button("Choose a folder…") { model.chooseSaveFolder() }
                        } label: {
                            Text(model.saveLabel).lineLimit(1).truncationMode(.middle)
                        }
                        .frame(maxWidth: .infinity)
                        Toggle("Folder per file", isOn: $model.subfolder)
                            .toggleStyle(.checkbox)
                    }
                }
                Divider()
                SettingRow(icon: "slider.horizontal.3", title: "Quality") {
                    HStack(spacing: 8) {
                        Picker("", selection: $model.hapFormat) {
                            Text("HAP · standard").tag("hap")
                            Text("HAP Q · best quality").tag("hap_q")
                            Text("HAP Alpha · transparency").tag("hap_alpha")
                        }
                        .labelsHidden()
                        .disabled(!model.preset.usesHap)
                        Picker("", selection: $model.sampleRate) {
                            Text("48 kHz").tag(48000)
                            Text("44.1 kHz").tag(44100)
                        }
                        .labelsHidden()
                        .frame(width: 100)
                        .disabled(!model.preset.usesRate)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(model.previewLines.enumerated()), id: \.offset) { i, line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(i == 0 ? Color.secondary : Color.primary.opacity(0.8))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))
            }
        }
        .disabled(model.phase == .working)
        .opacity(model.phase == .working ? 0.6 : 1)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.shield")
            Text("Your original files are never changed.")
            Spacer()
            if model.lastFolder != nil {
                Button { model.revealLast() } label: {
                    Label("Last output", systemImage: "arrow.up.forward.square")
                }
                .buttonStyle(.link)
            }
        }
        .font(.system(size: 11))
        .foregroundColor(.secondary)
    }
}

// MARK: - App

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let model = AppModel()
    private var window: NSWindow?
    private var statusItem: NSStatusItem?
    private let barMenu = NSMenu()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        buildMainMenu()
        model.onUpdate = { [weak self] in self?.updateChrome() }
        showWindow()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        barMenu.autoenablesItems = false
        barMenu.delegate = self
        item.menu = barMenu
        statusItem = item
        updateChrome()
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.model.checkForUpdates(manual: false)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.phase == .working else { return .terminateNow }
        let a = NSAlert()
        a.messageText = "A conversion is still running"
        a.informativeText = "Do you want to stop it and quit?"
        a.addButton(withTitle: "Keep converting")
        a.addButton(withTitle: "Stop and quit")
        if a.runModal() == .alertSecondButtonReturn {
            model.converter.cancel()
            return .terminateNow
        }
        return .terminateCancel
    }

    // Files dropped on the Dock icon
    func application(_ application: NSApplication, open urls: [URL]) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.showWindow()
            if self.model.phase == .working {
                self.model.alert("Still converting", "Wait for the current files to finish, then drop again.")
                return
            }
            self.model.start(urls)
        }
    }

    private func showWindow() {
        if window == nil {
            let host = NSHostingView(rootView: ContentView(model: model))
            host.translatesAutoresizingMaskIntoConstraints = false
            let effect = NSVisualEffectView()
            effect.material = .underWindowBackground
            effect.blendingMode = .behindWindow
            effect.state = .followsWindowActiveState
            effect.addSubview(host)
            NSLayoutConstraint.activate([
                host.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
                host.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
                host.topAnchor.constraint(equalTo: effect.topAnchor),
                host.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
            ])
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 790),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Recast"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.contentView = effect
            w.contentMinSize = NSSize(width: 560, height: 760)
            w.center()
            w.setFrameAutosaveName("RecastMainWindow")
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func showWindowAction() { showWindow() }
    @objc private func checkUpdatesAction() { showWindow(); model.checkForUpdates(manual: true) }
    @objc private func chooseAction() { showWindow(); model.chooseFiles() }

    private func buildMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Recast", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        let updates = NSMenuItem(title: "Check for Updates…", action: #selector(checkUpdatesAction), keyEquivalent: "")
        updates.target = self
        appMenu.addItem(updates)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Recast", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Recast", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let fileItem = NSMenuItem()
        main.addItem(fileItem)
        let fileMenu = NSMenu(title: "File")
        let open = NSMenuItem(title: "Choose Files…", action: #selector(chooseAction), keyEquivalent: "o")
        open.target = self
        fileMenu.addItem(open)
        let show = NSMenuItem(title: "Show Window", action: #selector(showWindowAction), keyEquivalent: "1")
        show.target = self
        fileMenu.addItem(show)
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu

        let editItem = NSMenuItem()
        main.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu

        NSApp.mainMenu = main
    }

    private func updateChrome() {
        let working = model.phase == .working
        let pct = Int((model.overall * 100).rounded())
        NSApp.dockTile.badgeLabel = working ? "\(pct)%" : nil
        guard let b = statusItem?.button else { return }
        let symbol = working ? "arrow.triangle.2.circlepath" : "film"
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "Recast") {
            img.isTemplate = true
            b.image = img
            b.imagePosition = .imageLeading
            b.title = working ? " \(pct)%" : ""
        } else {
            b.image = nil
            b.title = working ? "Recast \(pct)%" : "Recast"
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let working = model.phase == .working
        menu.addItem(label(working ? "Converting… \(Int((model.overall * 100).rounded()))%" : "Recast"))
        menu.addItem(.separator())
        menu.addItem(ClosureItem("Open Recast") { [weak self] in self?.showWindow() })
        menu.addItem(ClosureItem("Choose Files to Convert…", enabled: !working) { [weak self] in
            self?.showWindow()
            self?.model.chooseFiles()
        })
        if working {
            menu.addItem(ClosureItem("Cancel Conversion") { [weak self] in self?.model.cancel() })
        }
        menu.addItem(.separator())
        menu.addItem(ClosureItem("Quit Recast") { NSApp.terminate(nil) })
    }
}

@main
struct D3ReadyMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
