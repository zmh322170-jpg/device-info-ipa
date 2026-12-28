import SwiftUI
import UIKit
import AVFoundation

// MARK: - 规格参数（查表）

struct DeviceSpecs {
    var chip: String?
    var process: String?
    var gpu: String?
    var memory: String?
    var camera: String?
    var peakBrightness: String?
}

enum SpecTable {
    static func specs(for identifier: String) -> DeviceSpecs? {
        switch identifier {
        // iPhone 18 系列（2026）
        case "iPhone19,2", "iPhone19,3", "iPhone19,7":
            return DeviceSpecs(chip: "Apple A20 Pro", process: "2 纳米",
                               gpu: "6 核 GPU", memory: "12GB LPDDR5X",
                               camera: "4800 万像素三摄（主摄/超广角/长焦）",
                               peakBrightness: "户外峰值 3000 尼特")
        case "iPhone19,4":
            return DeviceSpecs(chip: "Apple A20 Pro", process: "2 纳米",
                               gpu: "6 核 GPU", memory: "12GB LPDDR5X",
                               camera: "4800 万像素双摄",
                               peakBrightness: "户外峰值 3000 尼特")
        // iPhone 17 系列
        case "iPhone18,1", "iPhone18,2":
            return DeviceSpecs(chip: "Apple A19 Pro", process: "3 纳米（第三代）",
                               gpu: "6 核 GPU", memory: "12GB LPDDR5X",
                               camera: "4800 万像素三摄（主摄/超广角/长焦）",
                               peakBrightness: "户外峰值 3000 尼特")
        case "iPhone18,4":
            return DeviceSpecs(chip: "Apple A19 Pro", process: "3 纳米（第三代）",
                               gpu: "5 核 GPU", memory: "12GB LPDDR5X",
                               camera: "4800 万像素单摄",
                               peakBrightness: "户外峰值 3000 尼特")
        case "iPhone18,3":
            return DeviceSpecs(chip: "Apple A19", process: "3 纳米（第三代）",
                               gpu: "5 核 GPU", memory: "8GB LPDDR5X",
                               camera: "4800 万像素双摄",
                               peakBrightness: "户外峰值 3000 尼特")
        case "iPhone18,5":
            return DeviceSpecs(chip: "Apple A19", process: "3 纳米（第三代）",
                               gpu: "4 核 GPU", memory: "8GB LPDDR5X",
                               camera: "4800 万像素单摄",
                               peakBrightness: "户外峰值 1200 尼特")
        // iPhone 16 系列
        case "iPhone17,1", "iPhone17,2":
            return DeviceSpecs(chip: "Apple A18 Pro", process: "3 纳米（第二代）",
                               gpu: "6 核 GPU", memory: "8GB LPDDR5X",
                               camera: "4800 万像素三摄",
                               peakBrightness: "户外峰值 2000 尼特")
        case "iPhone17,3", "iPhone17,4":
            return DeviceSpecs(chip: "Apple A18", process: "3 纳米（第二代）",
                               gpu: "5 核 GPU", memory: "8GB LPDDR5X",
                               camera: "4800 万像素双摄",
                               peakBrightness: "户外峰值 2000 尼特")
        case "iPhone17,5":
            return DeviceSpecs(chip: "Apple A18", process: "3 纳米（第二代）",
                               gpu: "4 核 GPU", memory: "8GB LPDDR5X",
                               camera: "4800 万像素单摄",
                               peakBrightness: "户外峰值 1200 尼特")
        // iPhone 15 系列
        case "iPhone16,1", "iPhone16,2":
            return DeviceSpecs(chip: "Apple A17 Pro", process: "3 纳米",
                               gpu: "6 核 GPU", memory: "8GB LPDDR5",
                               camera: "4800 万像素三摄",
                               peakBrightness: "户外峰值 2000 尼特")
        case "iPhone15,4", "iPhone15,5":
            return DeviceSpecs(chip: "Apple A16", process: "4 纳米",
                               gpu: "5 核 GPU", memory: "6GB LPDDR5",
                               camera: "4800 万像素双摄",
                               peakBrightness: "户外峰值 2000 尼特")
        default:
            return nil
        }
    }
}

struct SpecsSection: View {
    var body: some View {
        if let specs = SpecTable.specs(for: DeviceInfo.machineIdentifier) {
            GlassSection(title: "规格参数", icon: "list.bullet.rectangle", tint: .indigo,
                         footer: "按机型查表显示的官方规格，非实时读取。") {
                rows(specs)
            }
        }
    }

    @ViewBuilder
    private func rows(_ specs: DeviceSpecs) -> some View {
        let items: [(String, String, String?, Color)] = [
            ("cpu", "芯片", specs.chip, .blue),
            ("ruler", "制程", specs.process, .teal),
            ("rectangle.3.group", "GPU", specs.gpu, .purple),
            ("memorychip", "内存规格", specs.memory, .indigo),
            ("camera", "摄像头", specs.camera, .pink),
            ("sun.max", "屏幕峰值亮度", specs.peakBrightness, .orange),
        ].filter { $0.2 != nil }
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10),
                            GridItem(.flexible(), spacing: 10)],
                  spacing: 10) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                MetricTile(icon: item.0, label: item.1,
                           value: item.2 ?? "", tint: item.3)
            }
        }
    }
}

// MARK: - 硬件测试工具

struct HardwareTestSection: View {
    @State private var showDeadPixel = false
    @State private var showTouchTest = false
    @StateObject private var speaker = SpeakerTester()
    @StateObject private var microphone = MicrophoneTester()
    @State private var torchOn = false
    @State private var torchStatus = ""

    var body: some View {
        GlassSection(title: "真机检测", icon: "wrench.and.screwdriver", tint: .orange,
                     footer: "扬声器/听筒测试请调高音量并摘下耳机；坏点检测点击切换颜色，下滑退出。") {
            HStack(spacing: 8) {
                testButton("左声道", "speaker.wave.2") { speaker.play(pan: -1, earpiece: false) }
                testButton("右声道", "speaker.wave.2") { speaker.play(pan: 1, earpiece: false) }
            }
            HStack(spacing: 8) {
                testButton("听筒", "phone") { speaker.play(pan: 0, earpiece: true) }
                testButton(microphone.running ? "测麦克风中…" : "麦克风", "mic") {
                    microphone.start()
                }
            }
            if !microphone.statusText.isEmpty {
                GlassRow(icon: "mic", title: "麦克风自检",
                         value: microphone.statusText, tint: .pink)
            }
            HStack(spacing: 8) {
                testButton("震动", "iphone.radiowaves.left.and.right") {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
                testButton(torchOn ? "关闪光灯" : "闪光灯", "flashlight.on.fill") {
                    toggleTorch()
                }
            }
            if !torchStatus.isEmpty {
                GlassRow(icon: "flashlight.on.fill", title: "闪光灯",
                         value: torchStatus, tint: .yellow)
            }
            HStack(spacing: 8) {
                testButton("屏幕纯色/坏点", "rectangle.inset.filled") { showDeadPixel = true }
                testButton("触控轨迹/多点", "hand.draw") { showTouchTest = true }
            }
        }
        .fullScreenCover(isPresented: $showDeadPixel) { DeadPixelView() }
        .fullScreenCover(isPresented: $showTouchTest) { TouchTestView() }
        .onDisappear {
            if torchOn { toggleTorch() }
            microphone.stop()
        }
    }

    private func testButton(_ title: String, _ icon: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
        }
        .buttonStyle(.glass)
    }

    private func toggleTorch() {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(for: .video), device.hasTorch else {
            torchStatus = "此设备没有闪光灯"
            return
        }
        do {
            try device.lockForConfiguration()
            if torchOn {
                device.torchMode = .off
                torchOn = false
                torchStatus = "已关闭"
            } else {
                try device.setTorchModeOn(level: 0.6)
                torchOn = true
                torchStatus = "已开启"
            }
            device.unlockForConfiguration()
        } catch {
            torchStatus = "闪光灯不可用"
        }
    }
}

/// 扬声器左右声道与听筒发声：正弦音 + 声道平衡/输出路由
final class SpeakerTester: ObservableObject {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var configured = false

    func play(pan: Float, earpiece: Bool) {
        do {
            let session = AVAudioSession.sharedInstance()
            if earpiece {
                try session.setCategory(.playAndRecord, mode: .default)
            } else {
                try session.setCategory(.playback, mode: .default)
            }
            try session.setActive(true)
            try session.overrideOutputAudioPort(earpiece ? .none : .speaker)
        } catch { return }
        if !configured {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: nil)
            configured = true
        }
        if !engine.isRunning { try? engine.start() }
        player.pan = pan
        let sampleRate = 44100.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate,
                                         channels: 2),
              let buffer = AVAudioPCMBuffer(pcmFormat: format,
                                            frameCapacity: AVAudioFrameCount(sampleRate)) else {
            return
        }
        buffer.frameLength = AVAudioFrameCount(sampleRate)
        if let channels = buffer.floatChannelData {
            for frame in 0..<Int(sampleRate) {
                let t = Double(frame) / sampleRate
                let envelope = min(1.0, min(t, 1.0 - t) * 10)
                let value = Float(sin(2 * Double.pi * 660 * t) * 0.4 * envelope)
                channels[0][frame] = value
                channels[1][frame] = value
            }
        }
        player.stop()
        player.scheduleBuffer(buffer, at: nil, options: [])
        player.play()
    }
}

/// 麦克风自检：录 3 秒电平，不保存录音内容供回放
final class MicrophoneTester: ObservableObject {
    @Published var running = false
    @Published var statusText = ""
    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var peak: Float = -160
    private var ticks = 0

    func start() {
        guard !running else { return }
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                if granted { self?.begin() }
                else { self?.statusText = "麦克风权限被拒绝" }
            }
        }
    }

    func stop() {
        timer?.invalidate(); timer = nil
        recorder?.stop(); recorder = nil
        running = false
    }

    private func begin() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement)
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("mic-self-test.caf")
            let recorder = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: Int(kAudioFormatAppleIMA4),
                AVSampleRateKey: 44100.0,
                AVNumberOfChannelsKey: 1,
            ])
            recorder.isMeteringEnabled = true
            recorder.record()
            self.recorder = recorder
            running = true
            peak = -160
            ticks = 0
            statusText = "请对着手机说话…"
            timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                self?.poll()
            }
        } catch {
            statusText = "麦克风不可用"
        }
    }

    private func poll() {
        guard let recorder else { return }
        recorder.updateMeters()
        peak = max(peak, recorder.peakPower(forChannel: 0))
        ticks += 1
        if ticks >= 12 {
            let result = peak
            stop()
            statusText = result > -50
                ? String(format: "正常，峰值 %.0f dBFS", result)
                : "没收到声音，检查麦克风"
        }
    }
}

/// 坏点检测：全屏纯色点击切换，下滑退出
struct DeadPixelView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    private let colors: [(String, Color)] = [
        ("白", .white), ("黑", .black), ("红", .red),
        ("绿", .green), ("蓝", .blue), ("灰", .gray),
    ]

    var body: some View {
        colors[index].1
            .ignoresSafeArea()
            .overlay(alignment: .bottom) {
                Text("\(colors[index].0)色 · 点击切换 · 下滑退出")
                    .font(.caption)
                    .foregroundStyle(colors[index].0 == "白" ? .black : .white)
                    .opacity(0.6)
                    .padding(.bottom, 32)
            }
            .onTapGesture {
                index = (index + 1) % colors.count
            }
            .gesture(
                DragGesture(minimumDistance: 60).onEnded { value in
                    if value.translation.height > 60 { dismiss() }
                }
            )
            .statusBarHidden(true)
    }
}

/// 触摸测试：画轨迹 + 多点计数
struct TouchTestView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var touchCount = 0
    @State private var maxTouches = 0
    @State private var clearID = UUID()

    var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
            TouchCanvas(clearID: clearID) { count in
                touchCount = count
                maxTouches = max(maxTouches, count)
            }
            .ignoresSafeArea()
            VStack {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    StatusPill(text: "当前 \(touchCount) 指 · 最多 \(maxTouches) 指",
                               icon: "hand.draw", tint: .blue)
                    Spacer()
                    Button { clearID = UUID(); maxTouches = 0 } label: {
                        Image(systemName: "trash.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(16)
                Text("手指划过屏幕画轨迹，看有没有断线；多指同时按看识别数量。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .statusBarHidden(true)
    }
}

struct TouchCanvas: UIViewRepresentable {
    let clearID: UUID
    let onCount: (Int) -> Void

    func makeUIView(context: Context) -> TouchDrawView {
        let view = TouchDrawView()
        view.onCount = onCount
        return view
    }

    func updateUIView(_ uiView: TouchDrawView, context: Context) {
        uiView.onCount = onCount
        if uiView.lastClearID != clearID {
            uiView.lastClearID = clearID
            uiView.clear()
        }
    }
}

final class TouchDrawView: UIView {
    var onCount: ((Int) -> Void)?
    var lastClearID: UUID?
    private var paths: [ObjectIdentifier: UIBezierPath] = [:]
    private var finishedPaths: [UIBezierPath] = []
    private let colors: [UIColor] = [.systemBlue, .systemRed, .systemGreen,
                                     .systemOrange, .systemPurple, .systemTeal]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func clear() {
        paths.removeAll()
        finishedPaths.removeAll()
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        for (index, path) in (finishedPaths + Array(paths.values)).enumerated() {
            colors[index % colors.count].setStroke()
            path.lineWidth = 4
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let path = UIBezierPath()
            path.move(to: touch.location(in: self))
            paths[ObjectIdentifier(touch)] = path
        }
        reportCount(event)
        setNeedsDisplay()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            paths[ObjectIdentifier(touch)]?.addLine(to: touch.location(in: self))
        }
        reportCount(event)
        setNeedsDisplay()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finish(touches)
        reportCount(event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finish(touches)
        reportCount(event)
    }

    private func finish(_ touches: Set<UITouch>) {
        for touch in touches {
            if let path = paths.removeValue(forKey: ObjectIdentifier(touch)) {
                finishedPaths.append(path)
            }
        }
        setNeedsDisplay()
    }

    private func reportCount(_ event: UIEvent?) {
        let count = event?.allTouches?.filter {
            $0.phase == .began || $0.phase == .moved || $0.phase == .stationary
        }.count ?? paths.count
        onCount?(count)
    }
}
