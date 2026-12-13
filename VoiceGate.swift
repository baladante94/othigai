import AVFoundation
import Combine
import AppKit
import SoundAnalysis

final class VoiceGate: NSObject, ObservableObject, SNResultsObserving {
    static let shared = VoiceGate()

    @Published private(set) var hearing = false

    private let engine = AVAudioEngine()
    private var wanted = false
    private var floor: Float = -50
    private var lastVoice: TimeInterval = 0
    private var lastSpeech: TimeInterval = 0
    private var analyzer: SNAudioStreamAnalyzer?
    private let analysisQueue = DispatchQueue(label: "othigai.voice-gate")
    private var bag = Set<AnyCancellable>()

    private override init() {
        super.init()
        let store = Store.shared
        Publishers.CombineLatest3(store.$playing, store.$voiceActivated, store.$noteMode)
            .map { $0 && $1 && !$2 }
            .removeDuplicates()
            .sink { [weak self] in self?.setListening($0) }
            .store(in: &bag)
    }

    private func setListening(_ on: Bool) {
        wanted = on
        if engine.isRunning {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        hearing = false
        lastVoice = 0
        lastSpeech = 0
        analyzer = nil
        guard on else { return }
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
            DispatchQueue.main.async {
                guard let self, self.wanted, !self.engine.isRunning else { return }
                if granted { self.listen() } else { self.giveUp() }
            }
        }
    }

    private func listen() {
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        let format = input.outputFormat(forBus: 0)
        let analyzer = SNAudioStreamAnalyzer(format: format)
        do {
            let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
            request.windowDuration = CMTime(seconds: 1, preferredTimescale: 48000)
            request.overlapFactor = 0.75
            try analyzer.add(request, withObserver: self)
        } catch {
            return giveUp()
        }
        self.analyzer = analyzer
        let queue = analysisQueue
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, time in
            queue.async { analyzer.analyze(buffer, atAudioFramePosition: time.sampleTime) }
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            var sum: Float = 0
            for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
            let level = 10 * log10(max(sum / Float(buffer.frameLength), 1e-10))
            DispatchQueue.main.async { self?.hear(level) }
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            giveUp()
        }
    }

    private func hear(_ level: Float) {
        guard wanted else { return }
        floor = level < floor ? max(level, -70) : floor + 0.03
        let now = ProcessInfo.processInfo.systemUptime
        if level > floor + 12 && level > -50 { lastVoice = now }
        let speaking = now - lastVoice < 0.8 && now - lastSpeech < 0.8
        if speaking != hearing { hearing = speaking }
    }

    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let confidence = (result as? SNClassificationResult)?.classification(forIdentifier: "speech")?.confidence, confidence > 0.6 else { return }
        DispatchQueue.main.async { self.lastSpeech = ProcessInfo.processInfo.systemUptime }
    }

    private func giveUp() {
        NSSound.beep()
        Store.shared.voiceActivated = false
    }
}
