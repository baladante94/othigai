import AVFoundation
import Combine
import ScreenCaptureKit
import Speech

struct Caption: Identifiable, Equatable {
    let id = UUID()
    let who: String
    let text: String
}

final class Transcriber: NSObject, ObservableObject, SCStreamOutput, SCStreamDelegate {
    static let shared = Transcriber()

    @Published private(set) var running = false
    @Published private(set) var captions: [Caption] = []
    @Published private(set) var partials: [String: String] = [:]
    @Published private(set) var notice: String?

    private let engine = AVAudioEngine()
    private var stream: SCStream?
    private var mic: Channel?
    private var them: Channel?
    private let audioQueue = DispatchQueue(label: "othigai.system-audio")

    func toggle() { running ? stop() : start() }

    func start() {
        guard !running else { return }
        notice = nil
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self else { return }
                guard status == .authorized else { return self.fail("Allow Speech Recognition for Othigai in System Settings, Privacy & Security.") }
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    DispatchQueue.main.async {
                        guard granted else { return self.fail("Allow the Microphone for Othigai in System Settings, Privacy & Security.") }
                        self.begin()
                    }
                }
            }
        }
    }

    func stop() {
        running = false
        mic?.stop()
        them?.stop()
        mic = nil
        them = nil
        if engine.isRunning {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        let old = stream
        stream = nil
        Task { try? await old?.stopCapture() }
        partials = [:]
    }

    func clear() {
        captions = []
        partials = [:]
    }

    var transcript: String { captions.map { "\($0.who): \($0.text)" }.joined(separator: "\n") }

    private func fail(_ message: String) {
        notice = message
        stop()
    }

    private func begin() {
        guard let recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(), recognizer.supportsOnDeviceRecognition else {
            return fail("On-device speech recognition is not available for this language. Add it in System Settings, Keyboard, Dictation.")
        }
        let mic = Channel(who: "You", recognizer: recognizer, owner: self)
        let them = Channel(who: "Them", recognizer: recognizer, owner: self)
        self.mic = mic
        self.them = them
        mic.start()
        them.start()

        let input = engine.inputNode
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: input.outputFormat(forBus: 0)) { [weak mic] buffer, _ in mic?.append(buffer) }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            return fail("Could not start the microphone.")
        }
        running = true

        Task { await startSystemAudio() }
    }

    private func startSystemAudio() async {
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            return await MainActor.run { notice = "Only your voice is heard. Allow Screen & System Audio Recording for Othigai in System Settings, Privacy & Security, then restart the app." }
        }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first else { throw CocoaError(.fileNoSuchFile) }
            let config = SCStreamConfiguration()
            config.capturesAudio = true
            config.excludesCurrentProcessAudio = true
            config.sampleRate = 48000
            config.channelCount = 1
            config.width = 2
            config.height = 2
            config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
            let stream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: config, delegate: self)
            try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioQueue)
            try await stream.startCapture()
            await MainActor.run {
                if running { self.stream = stream } else { Task { try? await stream.stopCapture() } }
            }
        } catch {
            await MainActor.run { notice = "Only your voice is heard. Could not capture call audio." }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid, let buffer = Self.pcm(sampleBuffer) else { return }
        them?.append(buffer)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { if self.running { self.notice = "Call audio stopped. Only your voice is heard." } }
    }

    private static func pcm(_ sample: CMSampleBuffer) -> AVAudioPCMBuffer? {
        guard let description = CMSampleBufferGetFormatDescription(sample),
              var asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee,
              let format = AVAudioFormat(streamDescription: &asbd) else { return nil }
        let frames = AVAudioFrameCount(CMSampleBufferGetNumSamples(sample))
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
        buffer.frameLength = frames
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(frames), into: buffer.mutableAudioBufferList)
        return status == noErr ? buffer : nil
    }

    fileprivate func publish(_ who: String, partial: String) {
        DispatchQueue.main.async { self.partials[who] = partial }
    }

    fileprivate func commit(_ who: String, text: String) {
        DispatchQueue.main.async {
            self.partials[who] = nil
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            self.captions.append(Caption(who: who, text: trimmed))
            if self.captions.count > 300 { self.captions.removeFirst(self.captions.count - 300) }
        }
    }

    fileprivate final class Channel {
        let who: String
        let recognizer: SFSpeechRecognizer
        unowned let owner: Transcriber
        private let lock = NSLock()
        private var request: SFSpeechAudioBufferRecognitionRequest?
        private var task: SFSpeechRecognitionTask?
        private var active = false

        init(who: String, recognizer: SFSpeechRecognizer, owner: Transcriber) {
            self.who = who
            self.recognizer = recognizer
            self.owner = owner
        }

        func start() {
            lock.lock()
            active = true
            lock.unlock()
            listen()
        }

        func stop() {
            lock.lock()
            active = false
            request?.endAudio()
            task?.cancel()
            request = nil
            task = nil
            lock.unlock()
        }

        func append(_ buffer: AVAudioPCMBuffer) {
            lock.lock()
            let request = request
            lock.unlock()
            request?.append(buffer)
        }

        private func listen() {
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = true
            request.addsPunctuation = true
            let task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                guard let self else { return }
                if let result {
                    let text = result.bestTranscription.formattedString
                    if result.isFinal { self.owner.commit(self.who, text: text) } else { self.owner.publish(self.who, partial: text) }
                }
                if result?.isFinal == true || error != nil {
                    if error != nil, let text = result?.bestTranscription.formattedString { self.owner.commit(self.who, text: text) }
                    self.restart()
                }
            }
            lock.lock()
            self.request = request
            self.task = task
            lock.unlock()
        }

        private func restart() {
            lock.lock()
            let on = active
            request = nil
            task = nil
            lock.unlock()
            guard on else { return }
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self else { return }
                self.lock.lock()
                let on = self.active
                self.lock.unlock()
                if on { self.listen() }
            }
        }
    }
}
