import SwiftUI
import UIKit
import AVKit
import AVFoundation
import CoreMedia
import Network
import UniformTypeIdentifiers
import Darwin

// MARK: - v4.0 新增功能
//
// 功能与布局思路借鉴以下开源项目（实现为本项目自写，未整段复制代码）：
// - LilaShift (GPL-3.0) https://github.com/fafa888uk/LilaShift-3.0 工具页组织/网络探针
// - BattLab (GPL-3.0) https://github.com/huami1314/BattLab Analytics 日志电池健康字段
// - PhonePulse (GPL-3.0) https://github.com/Adrian-0925/phonepulse 仪表盘布局/画中画悬浮网速
// - RAMForge (MIT) https://github.com/StarrySkyehk/RAMForge 内存配额/FPS 呈现
// - DebugSwift (MIT) https://github.com/DebugSwift/DebugSwift FPS/CPU/内存实时监测呈现

// MARK: - 迷你曲线

struct Sparkline: View {
    let values: [Double]
    var tint: Color = .blue
    var body: some View {
        GeometryReader { geo in
            let maxV = max(values.max() ?? 1, 1)
            let minV = min(values.min() ?? 0, 0)
            let range = max(maxV - minV, 0.001)
            Path { path in
                guard values.count > 1 else { return }
                for (i, v) in values.enumerated() {
                    let x = geo.size.width * CGFloat(i) / CGFloat(values.count - 1)
                    let y = geo.size.height * (1 - CGFloat((v - minV) / range))
                    if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .frame(height: 36)
    }
}

// MARK: - 性能监测（FPS / CPU / 内存）

final class PerformanceManager: NSObject, ObservableObject {
    @Published var fps: Double = 0
    @Published var cpuHistory: [Double] = []
    @Published var memHistory: [Double] = []
    @Published var footprintMB: Double?
    @Published var availableMB: Double?

    private var displayLink: CADisplayLink?
    private var frameCount = 0
    private var lastFPSDate = Date()
    private var timer: Timer?
    private let cpu = CPUUsageManager()

    func start() {
        guard timer == nil else { return }
        cpu.start()
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.sample()
        }
    }

    func stop() {
        displayLink?.invalidate(); displayLink = nil
        timer?.invalidate(); timer = nil
        cpu.stop()
    }

    @objc private func tick(_ link: CADisplayLink) {
        frameCount += 1
        let now = Date()
        let elapsed = now.timeIntervalSince(lastFPSDate)
        if elapsed >= 0.5 {
            fps = Double(frameCount) / elapsed
            frameCount = 0
            lastFPSDate = now
        }
    }

    private func sample() {
        if let usage = cpu.usagePercent {
            cpuHistory.append(usage)
            if cpuHistory.count > 60 { cpuHistory.removeFirst(cpuHistory.count - 60) }
        }
        if let fp = Self.physFootprintBytes() {
            footprintMB = Double(fp) / 1_000_000
            memHistory.append(Double(fp) / 1_000_000)
            if memHistory.count > 60 { memHistory.removeFirst(memHistory.count - 60) }
        }
        availableMB = Self.availableMemoryMB()
    }

    var cpuText: String {
        cpu.usagePercent.map { String(format: "%.0f%%", $0) } ?? "采样中…"
    }

    /// 本 App 物理内存占用（task_vm_info.phys_footprint，Jetsam 计量口径）
    static func physFootprintBytes() -> UInt64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return info.phys_footprint
    }

    static func availableMemoryMB() -> Double? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let pageSize = Double(vm_kernel_page_size)
        let pages = Double(stats.free_count) + Double(stats.inactive_count)
            + Double(stats.speculative_count)
        return pages * pageSize / 1_000_000
    }
}

struct PerformanceSection: View {
    @StateObject private var perf = PerformanceManager()
    var body: some View {
        GlassSection(title: "实时性能", icon: "gauge.with.needle", tint: .red,
                     footer: "FPS 为本 App 界面刷新率；CPU 为全机占用；内存占用为本 App 物理占用（系统回收计量口径）。") {
            HStack(spacing: 10) {
                MetricTile(icon: "speedometer", label: "帧率 FPS",
                           value: perf.fps > 0 ? String(format: "%.0f", perf.fps) : "采样中…",
                           detail: "屏幕上限 \(UIScreen.main.maximumFramesPerSecond) Hz", tint: .red)
                MetricTile(icon: "cpu", label: "CPU 占用", value: perf.cpuText, tint: .orange)
            }
            if perf.cpuHistory.count > 1 {
                Sparkline(values: perf.cpuHistory, tint: .orange)
            }
            HStack(spacing: 10) {
                MetricTile(icon: "memorychip", label: "本 App 内存",
                           value: perf.footprintMB.map { String(format: "%.0f MB", $0) } ?? "采样中…",
                           tint: .teal)
                MetricTile(icon: "memorychip", label: "系统可用内存",
                           value: perf.availableMB.map { String(format: "%.0f MB", $0) } ?? "采样中…",
                           tint: .green)
            }
            if perf.memHistory.count > 1 {
                Sparkline(values: perf.memHistory, tint: .teal)
            }
        }
        .onAppear { perf.start() }
        .onDisappear { perf.stop() }
    }
}

// MARK: - 电池健康（Analytics 日志导入解析）

struct BatteryHealth: Codable {
    var cycleCount: Int?
    var designCapacity: Int?
    var nominalCapacity: Int?
    var maxCapacityPercent: Double?
    var weightedRa: Int?
    var qmax: Int?
    var sourceName: String = ""
    var importedAt: Date = Date()

    var healthPercent: Double? {
        if let p = maxCapacityPercent { return p }
        if let n = nominalCapacity, let d = designCapacity, d > 0 {
            return Double(n) / Double(d) * 100
        }
        return nil
    }
}

enum BatteryHealthParser {
    /// 从 Analytics / log-aggregated 日志文本里提取电池健康字段。
    /// 字段名参考 BattLab (GPL-3.0) 的公开字段说明，解析实现为自写。
    static func parse(_ text: String, sourceName: String) -> BatteryHealth? {
        func intValue(_ keys: [String]) -> Int? {
            for key in keys {
                if let v = number(after: key, in: text) { return Int(v) }
            }
            return nil
        }
        var health = BatteryHealth(sourceName: sourceName)
        health.cycleCount = intValue(["last_value_CycleCount", "CycleCount"])
        health.designCapacity = intValue(["last_value_DesignCapacity", "DesignCapacity"])
        health.nominalCapacity = intValue(["last_value_NominalChargeCapacity",
                                           "NominalChargeCapacity", "AppleRawMaxCapacity"])
        health.maxCapacityPercent = number(after: "last_value_MaximumCapacityPercent", in: text)
            ?? number(after: "MaximumCapacityPercent", in: text)
        health.weightedRa = intValue(["last_value_WeightedRa", "WeightedRa"])
        health.qmax = intValue(["last_value_QmaxCell0", "QmaxCell0", "last_value_MaximumQmax"])
        let found = health.cycleCount != nil || health.nominalCapacity != nil
            || health.maxCapacityPercent != nil
        return found ? health : nil
    }

    private static func number(after key: String, in text: String) -> Double? {
        // 匹配 key 后 40 字符内的第一个数字（兼容 "key":123 / key=123 / key 123）
        guard let range = text.range(of: key) else { return nil }
        let tail = text[range.upperBound...].prefix(40)
        var digits = ""
        var started = false
        for ch in tail {
            if ch.isNumber || (ch == "." && started) {
                digits.append(ch); started = true
            } else if started {
                break
            }
        }
        return Double(digits)
    }
}

final class BatteryHealthStore: ObservableObject {
    @Published var health: BatteryHealth?
    @Published var statusText = ""
    private let defaultsKey = "batteryHealth.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode(BatteryHealth.self, from: data) {
            health = decoded
        }
    }

    func importFile(_ url: URL) {
        statusText = "解析中…"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url),
                  let text = String(data: data, encoding: .utf8)
                    ?? String(data: data, encoding: .isoLatin1) else {
                DispatchQueue.main.async { self?.statusText = "文件读不了，换一份日志试试" }
                return
            }
            let parsed = BatteryHealthParser.parse(text, sourceName: url.lastPathComponent)
            DispatchQueue.main.async {
                if let parsed {
                    self?.health = parsed
                    if let encoded = try? JSONEncoder().encode(parsed) {
                        UserDefaults.standard.set(encoded, forKey: self?.defaultsKey ?? "")
                    }
                    self?.statusText = "解析成功"
                } else {
                    self?.statusText = "这份日志里没找到电池健康字段，选 log-aggregated 开头的那份"
                }
            }
        }
    }
}

struct BatteryHealthSection: View {
    @StateObject private var store = BatteryHealthStore()
    @State private var showImporter = false

    var body: some View {
        GlassSection(title: "电池健康", icon: "battery.100.bolt", tint: .green,
                     footer: "iOS 不给普通 App 直接读循环次数。去「设置 → 隐私与安全性 → 分析与改进 → 分析数据」，找 log-aggregated 开头的文件分享/存储后，在这里导入解析。数据为日志快照，可能滞后数小时。") {
            if let h = store.health {
                if let percent = h.healthPercent {
                    BarGauge(label: "健康度（最大容量）",
                             valueText: String(format: "%.0f%%", percent),
                             fraction: percent / 100,
                             tint: percent >= 80 ? .green : .orange)
                }
                if let cycle = h.cycleCount {
                    GlassRow(icon: "arrow.triangle.2.circlepath", title: "循环次数",
                             value: "\(cycle) 次", tint: .blue)
                }
                if let nominal = h.nominalCapacity {
                    GlassRow(icon: "battery.75", title: "满充容量",
                             value: "\(nominal) mAh", tint: .green)
                }
                if let design = h.designCapacity {
                    GlassRow(icon: "battery.100", title: "设计容量",
                             value: "\(design) mAh", tint: .gray)
                }
                if let ra = h.weightedRa {
                    GlassRow(icon: "waveform.path", title: "电芯内阻",
                             value: "\(ra) mΩ", tint: .purple)
                }
                if let qmax = h.qmax {
                    GlassRow(icon: "bolt.batteryblock", title: "Qmax",
                             value: "\(qmax) mAh", tint: .indigo)
                }
                Text("来源：\(h.sourceName)")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            } else {
                Text("还没导入日志，导入后这里显示循环次数、健康度、容量和内阻。")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Button { showImporter = true } label: {
                Label("导入 Analytics 日志", systemImage: "doc.badge.plus")
                    .frame(maxWidth: .infinity).padding(.vertical, 5)
            }
            .buttonStyle(.glassProminent)
            if !store.statusText.isEmpty {
                Text(store.statusText).font(.caption).foregroundStyle(.secondary)
            }
        }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.data, .text, .plainText]) { result in
            if case .success(let url) = result { store.importFile(url) }
        }
    }
}

// MARK: - 画中画悬浮网速

final class FloatingSpeedManager: NSObject, ObservableObject {
    @Published var isActive = false
    @Published var statusText = "未开启"
    let traffic = RealtimeTrafficManager()

    private var pipController: AVPictureInPictureController?
    private var displayLayer: AVSampleBufferDisplayLayer?
    private var timer: Timer?
    private var frameIndex: Int64 = 0

    var isSupported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    func toggle() {
        if isActive { stop() } else { start() }
    }

    private func start() {
        guard isSupported else {
            statusText = "这台设备不支持画中画"
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback)
            try session.setActive(true)
        } catch {
            statusText = "音频会话启动失败"
            return
        }
        traffic.start()
        let layer = AVSampleBufferDisplayLayer()
        layer.videoGravity = .resizeAspect
        displayLayer = layer
        let source = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: layer, playbackDelegate: self)
        let controller = AVPictureInPictureController(contentSource: source)
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = false
        pipController = controller
        enqueueFrame()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.enqueueFrame()
        }
        // 给图层一点时间收到第一帧再启动
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.pipController?.startPictureInPicture()
        }
        statusText = "启动中…"
    }

    private func stop() {
        pipController?.stopPictureInPicture()
        timer?.invalidate(); timer = nil
        traffic.stop()
        isActive = false
        statusText = "未开启"
    }

    private func enqueueFrame() {
        guard let layer = displayLayer else { return }
        let down = traffic.downloadText ?? "0 B/s"
        let up = traffic.uploadText ?? "0 B/s"
        guard let buffer = Self.makeFrame(download: down, upload: up,
                                          index: frameIndex) else { return }
        frameIndex += 1
        if layer.status == .failed { layer.flush() }
        layer.enqueue(buffer)
    }

    private static func makeFrame(download: String, upload: String,
                                  index: Int64) -> CMSampleBuffer? {
        let width = 360, height = 200
        var pixelBuffer: CVPixelBuffer?
        let attrs: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        guard CVPixelBufferCreate(kCFAllocatorDefault, width, height,
                                  kCVPixelFormatType_32ARGB, attrs as CFDictionary,
                                  &pixelBuffer) == kCVReturnSuccess,
              let buffer = pixelBuffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue) else { return nil }
        context.setFillColor(UIColor.black.withAlphaComponent(0.88).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 26, weight: .semibold),
            .foregroundColor: UIColor.white
        ]
        let valueAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 40, weight: .bold),
            .foregroundColor: UIColor.white
        ]
        // CGContext 原点在左下，翻转后按 UIKit 坐标画
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        ("↓ 下载" as NSString).draw(at: CGPoint(x: 24, y: 22), withAttributes: titleAttrs)
        (download as NSString).draw(at: CGPoint(x: 24, y: 56), withAttributes: valueAttrs)
        ("↑ 上传" as NSString).draw(at: CGPoint(x: 24, y: 112), withAttributes: titleAttrs)
        (upload as NSString).draw(at: CGPoint(x: 24, y: 146), withAttributes: valueAttrs)
        UIGraphicsPopContext()

        var formatDescription: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault, imageBuffer: buffer,
            formatDescriptionOut: &formatDescription) == noErr,
              let format = formatDescription else { return nil }
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 1),
            presentationTimeStamp: CMTime(value: index, timescale: 1),
            decodeTimeStamp: .invalid)
        var sampleBuffer: CMSampleBuffer?
        guard CMSampleBufferCreateForImageBuffer(
            allocator: kCFAllocatorDefault, imageBuffer: buffer, dataReady: true,
            makeDataReadyCallback: nil, refcon: nil, formatDescription: format,
            sampleTiming: &timing, sampleBufferOut: &sampleBuffer) == noErr else { return nil }
        return sampleBuffer
    }
}

extension FloatingSpeedManager: AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerDidStartPictureInPicture(
        _ controller: AVPictureInPictureController) {
        DispatchQueue.main.async { self.isActive = true; self.statusText = "悬浮窗已开启，切到其他 App 也能看" }
    }
    func pictureInPictureControllerDidStopPictureInPicture(
        _ controller: AVPictureInPictureController) {
        DispatchQueue.main.async {
            self.isActive = false; self.statusText = "未开启"
            self.timer?.invalidate(); self.timer = nil
            self.traffic.stop()
        }
    }
    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    failedToStartPictureInPictureWithError error: Error) {
        DispatchQueue.main.async {
            self.isActive = false
            self.statusText = "画中画启动失败：\(error.localizedDescription)"
            self.timer?.invalidate(); self.timer = nil
            self.traffic.stop()
        }
    }
}

extension FloatingSpeedManager: AVPictureInPictureSampleBufferPlaybackDelegate {
    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    setPlaying playing: Bool) {}
    func pictureInPictureControllerTimeRangeForPlayback(
        _ controller: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }
    func pictureInPictureControllerIsPlaybackPaused(
        _ controller: AVPictureInPictureController) -> Bool { false }
    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}
    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    skipByInterval skipInterval: CMTime,
                                    completion completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}

struct FloatingSpeedCard: View {
    @StateObject private var manager = FloatingSpeedManager()
    var body: some View {
        GlassSection(title: "悬浮网速", icon: "pip", tint: .blue,
                     footer: "画中画小窗实时显示上下行速度，切到其他 App 也在。") {
            HStack(spacing: 10) {
                MetricTile(icon: "arrow.down.circle", label: "实时下载",
                           value: manager.traffic.downloadText ?? "—", tint: .green)
                MetricTile(icon: "arrow.up.circle", label: "实时上传",
                           value: manager.traffic.uploadText ?? "—", tint: .orange)
            }
            Button { manager.toggle() } label: {
                Label(manager.isActive ? "关闭悬浮窗" : "开启悬浮窗",
                      systemImage: manager.isActive ? "pip.exit" : "pip.enter")
                    .frame(maxWidth: .infinity).padding(.vertical, 5)
            }
            .buttonStyle(.glassProminent)
            Text(manager.statusText).font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { manager.traffic.start() }
        .onDisappear { if !manager.isActive { manager.traffic.stop() } }
    }
}

// MARK: - 网络探针

final class NetworkProbe: ObservableObject {
    @Published var output: [String] = []
    @Published var running = false

    func ping(host: String) {
        run(title: "TCP Ping \(host)") { [weak self] in
            var lines: [String] = []
            for i in 1...4 {
                let start = Date()
                let ok = await Self.tcpConnect(host: host, port: 443, timeout: 3)
                let ms = Date().timeIntervalSince(start) * 1000
                lines.append(ok ? "第 \(i) 次：\(String(format: "%.0f", ms)) ms"
                                : "第 \(i) 次：超时/失败")
                self?.append(lines.last ?? "")
            }
            return lines
        }
    }

    func dns(host: String) {
        run(title: "DNS 查询 \(host)") { [weak self] in
            let addresses = Self.resolve(host: host)
            let lines = addresses.isEmpty ? ["解析失败"] : addresses
            lines.forEach { self?.append($0) }
            return lines
        }
    }

    func portCheck(host: String, port: UInt16) {
        run(title: "端口检测 \(host):\(port)") { [weak self] in
            let start = Date()
            let ok = await Self.tcpConnect(host: host, port: port, timeout: 4)
            let ms = Date().timeIntervalSince(start) * 1000
            let line = ok ? "端口开放（\(String(format: "%.0f", ms)) ms）" : "端口关闭或被拦截"
            self?.append(line)
            return [line]
        }
    }

    func httpTiming(urlText: String) {
        run(title: "HTTP 测时 \(urlText)") { [weak self] in
            let text = urlText.hasPrefix("http") ? urlText : "https://" + urlText
            guard let url = URL(string: text) else {
                self?.append("地址不对")
                return []
            }
            let start = Date()
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 10
                let (_, response) = try await URLSession.shared.data(for: request)
                let ms = Date().timeIntervalSince(start) * 1000
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                let line = "状态码 \(code)，总耗时 \(String(format: "%.0f", ms)) ms"
                self?.append(line)
                return [line]
            } catch {
                let line = "请求失败：\(error.localizedDescription)"
                self?.append(line)
                return [line]
            }
        }
    }

    private func run(title: String, work: @escaping () async -> [String]) {
        guard !running else { return }
        running = true
        output = [title]
        Task {
            _ = await work()
            await MainActor.run { self.running = false }
        }
    }

    private func append(_ line: String) {
        DispatchQueue.main.async { self.output.append(line) }
    }

    static func tcpConnect(host: String, port: UInt16, timeout: TimeInterval) async -> Bool {
        await withCheckedContinuation { continuation in
            let connection = NWConnection(
                host: NWEndpoint.Host(host),
                port: NWEndpoint.Port(rawValue: port) ?? 443,
                using: .tcp)
            let queue = DispatchQueue(label: "probe.tcp")
            var finished = false
            func finish(_ ok: Bool) {
                queue.async {
                    guard !finished else { return }
                    finished = true
                    connection.cancel()
                    continuation.resume(returning: ok)
                }
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .failed, .cancelled: finish(false)
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) { finish(false) }
        }
    }

    static func resolve(host: String) -> [String] {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &result) == 0, let first = result else {
            return []
        }
        defer { freeaddrinfo(result) }
        var addresses: [String] = []
        var pointer: UnsafeMutablePointer<addrinfo>? = first
        while let current = pointer {
            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(current.pointee.ai_addr, current.pointee.ai_addrlen,
                           &hostname, socklen_t(hostname.count),
                           nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: hostname)
                if !addresses.contains(ip) { addresses.append(ip) }
            }
            pointer = current.pointee.ai_next
        }
        return addresses
    }
}

struct NetworkProbeSection: View {
    @StateObject private var probe = NetworkProbe()
    @State private var host = "www.baidu.com"
    @State private var port = "443"

    var body: some View {
        GlassSection(title: "网络探针", icon: "waveform.path.ecg", tint: .cyan,
                     footer: "Ping 为 TCP 连接测时（iOS 沙盒不给原始 ICMP）；路由追踪同理做不了，用网关延迟和探针代替。") {
            TextField("域名或 IP", text: $host)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(10)
                .background(DS.tileFill, in: RoundedRectangle(cornerRadius: 10))
            HStack(spacing: 10) {
                probeButton("Ping") { probe.ping(host: host) }
                probeButton("DNS") { probe.dns(host: host) }
                probeButton("HTTP 测时") { probe.httpTiming(urlText: host) }
            }
            HStack(spacing: 10) {
                TextField("端口", text: $port)
                    .keyboardType(.numberPad)
                    .padding(10)
                    .frame(width: 90)
                    .background(DS.tileFill, in: RoundedRectangle(cornerRadius: 10))
                probeButton("检测端口") {
                    probe.portCheck(host: host, port: UInt16(port) ?? 443)
                }
            }
            if probe.running {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("探测中…").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            ForEach(Array(probe.output.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(size: 14, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func probeButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity).padding(.vertical, 4)
        }
        .buttonStyle(.glass)
        .disabled(probe.running || host.isEmpty)
    }
}

// MARK: - 工具页（探针 / 诊断报告 / 出处）

struct ToolsView: View {
    @StateObject private var network = NetworkMonitor()
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: DS.cardSpacing) {
                    FloatingSpeedCard()
                    NetworkProbeSection()
                    BatteryHealthSection()
                    diagnosticsSection
                    attributionSection
                }
                .padding(.horizontal, DS.pagePadding)
                .padding(.vertical, 8)
            }
            .glassPageBackground()
            .navigationTitle("工具")
        }
    }

    private var diagnosticsSection: some View {
        GlassSection(title: "诊断报告", icon: "doc.text.magnifyingglass", tint: .indigo,
                     footer: "一键复制全部设备信息，发给别人排查问题用。") {
            Button {
                UIPasteboard.general.string = DeviceInfo.allInfoText(
                    network: network.connectionText)
                copied = true
            } label: {
                Label(copied ? "已复制" : "复制全部设备信息",
                      systemImage: copied ? "checkmark" : "doc.on.doc")
                    .frame(maxWidth: .infinity).padding(.vertical, 5)
            }
            .buttonStyle(.glassProminent)
            ShareLink(item: DeviceInfo.allInfoText(network: network.connectionText)) {
                Label("分享诊断报告", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity).padding(.vertical, 5)
            }
            .buttonStyle(.glass)
        }
    }

    private var attributionSection: some View {
        GlassSection(title: "开源借鉴", icon: "heart.text.square", tint: .pink,
                     footer: "功能与布局思路借鉴下列开源项目，实现为自写；许可证全文见各仓库。") {
            GlassRow(icon: "wrench.and.screwdriver", title: "LilaShift（GPL-3.0）",
                     value: "工具页/探针", tint: .blue)
            GlassDivider()
            GlassRow(icon: "battery.100.bolt", title: "BattLab（GPL-3.0）",
                     value: "电池健康字段", tint: .green)
            GlassDivider()
            GlassRow(icon: "pip", title: "PhonePulse（GPL-3.0）",
                     value: "仪表盘/悬浮窗", tint: .cyan)
            GlassDivider()
            GlassRow(icon: "memorychip", title: "RAMForge（MIT）",
                     value: "内存/FPS", tint: .teal)
            GlassDivider()
            GlassRow(icon: "speedometer", title: "DebugSwift（MIT）",
                     value: "性能监测", tint: .red)
            GlassDivider()
            GlassRow(icon: "bolt", title: "MiniWatts（Apache-2.0）",
                     value: "电源传感器读法", tint: .orange)
        }
    }
}

// MARK: - 总览仪表盘（学 PhonePulse 首页：大卡 + 双列网格 + 曲线）

struct DashboardView: View {
    @StateObject private var perf = PerformanceManager()
    @StateObject private var traffic = RealtimeTrafficManager()
    @StateObject private var network = NetworkMonitor()
    @StateObject private var power = ChargingPowerManager()
    @State private var refreshID = UUID()

    private let columns = [GridItem(.flexible(), spacing: 12),
                           GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    BatteryHeroCard()
                    networkCard
                    LazyVGrid(columns: columns, spacing: 12) {
                        cpuCard
                        memoryCard
                        fpsCard
                        storageCard
                    }
                    FloatingSpeedCard()
                    deviceSummaryCard
                }
                .padding(.horizontal, DS.pagePadding)
                .padding(.vertical, 8)
                .id(refreshID)
            }
            .glassPageBackground()
            .navigationTitle("总览")
            .toolbar {
                Button { refreshID = UUID() } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .refreshable { refreshID = UUID() }
        }
        .onAppear { perf.start(); traffic.start(); power.start() }
        .onDisappear { perf.stop(); traffic.stop(); power.stop() }
    }

    private var networkCard: some View {
        GlassSection(title: "网络 · \(network.connectionText)",
                     icon: "network", tint: .cyan) {
            HStack(spacing: 10) {
                MetricTile(icon: "arrow.down.circle", label: "实时下载",
                           value: traffic.downloadText ?? "采样中…", tint: .green)
                MetricTile(icon: "arrow.up.circle", label: "实时上传",
                           value: traffic.uploadText ?? "采样中…", tint: .orange)
            }
            HStack(spacing: 10) {
                MetricTile(icon: "antenna.radiowaves.left.and.right", label: "蜂窝制式",
                           value: DeviceInfo.radioTechText, tint: .blue)
                MetricTile(icon: "simcard", label: "运营商",
                           value: DeviceInfo.carrierText, tint: .indigo)
            }
        }
    }

    private var cpuCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            cardHeader(icon: "cpu", title: "CPU", tint: .orange)
            Text(perf.cpuText).dsNumber(size: 26, weight: .bold)
            if perf.cpuHistory.count > 1 {
                Sparkline(values: perf.cpuHistory, tint: .orange)
            } else {
                Text("采样中…").font(.caption).foregroundStyle(.secondary)
                    .frame(height: 36)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.cardPadding).glassCard()
    }

    private var memoryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            cardHeader(icon: "memorychip", title: "内存", tint: .teal)
            Text(perf.availableMB.map { String(format: "%.0f MB", $0) } ?? "采样中…")
                .dsNumber(size: 26, weight: .bold)
            Text("可用 / 总 \(DeviceInfo.memoryText)")
                .font(.caption).foregroundStyle(.secondary)
            if perf.memHistory.count > 1 {
                Sparkline(values: perf.memHistory, tint: .teal)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.cardPadding).glassCard()
    }

    private var fpsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            cardHeader(icon: "speedometer", title: "帧率", tint: .red)
            Text(perf.fps > 0 ? String(format: "%.0f FPS", perf.fps) : "采样中…")
                .dsNumber(size: 26, weight: .bold)
            Text("屏幕上限 \(UIScreen.main.maximumFramesPerSecond) Hz · 热状态 \(DeviceInfo.thermalStateText)")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.cardPadding).glassCard()
    }

    private var storageCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            cardHeader(icon: "internaldrive", title: "存储", tint: .indigo)
            Text(DeviceInfo.freeStorageText).dsNumber(size: 26, weight: .bold)
            Text("可用 / 总 \(DeviceInfo.totalStorageText)")
                .font(.caption).foregroundStyle(.secondary)
            BarGauge(label: "已用", valueText: DeviceInfo.storageUsageText,
                     fraction: DeviceInfo.storageUsageFraction, tint: .indigo)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.cardPadding).glassCard()
    }

    private var deviceSummaryCard: some View {
        GlassSection(title: "设备", icon: "iphone", tint: .blue) {
            GlassRow(icon: "iphone.gen3", title: "型号",
                     value: "\(DeviceInfo.modelName)（\(DeviceInfo.machineIdentifier)）",
                     tint: .indigo)
            GlassDivider()
            GlassRow(icon: "gearshape", title: "系统",
                     value: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
                     tint: .gray)
            GlassDivider()
            GlassRow(icon: "clock", title: "已运行",
                     value: DeviceInfo.uptimeText, tint: .blue)
            if let temp = power.info?.temperatureC {
                GlassDivider()
                GlassRow(icon: "thermometer.medium", title: "电池温度",
                         value: String(format: "%.1f °C", temp), tint: .orange)
            }
        }
    }

    private func cardHeader(icon: String, title: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}
