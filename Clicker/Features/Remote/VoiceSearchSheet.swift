import AVFoundation
import Speech
import SwiftUI

/// Speak a title; Clicker types it on the TV. Recognition stays on the
/// iPhone when the language supports it, and nothing is recorded or stored.
@MainActor
@Observable
final class SpeechTranscriber {
    enum Phase: Equatable {
        case idle
        case listening
        case denied(String)
        case unavailable(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var transcript = ""
    private(set) var isOnDevice = false
    /// 0...1, from the microphone level, for the listening ring.
    private(set) var level: Double = 0

    private let recognizer = SFSpeechRecognizer()
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    func start() async {
        guard phase != .listening else { return }
        transcript = ""

        guard await Self.requestSpeechAccess() else {
            phase = .denied("Clicker needs speech recognition to hear you. Turn it on in Settings › Privacy & Security › Speech Recognition.")
            return
        }
        guard await AVAudioApplication.requestRecordPermission() else {
            phase = .denied("Clicker needs the microphone to hear you. Turn it on in Settings › Privacy & Security › Microphone.")
            return
        }
        guard let recognizer, recognizer.isAvailable else {
            phase = .unavailable("Speech recognition isn't available right now.")
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.taskHint = .search
            if recognizer.supportsOnDeviceRecognition {
                request.requiresOnDeviceRecognition = true
                isOnDevice = true
            } else {
                isOnDevice = false
            }

            let engine = AVAudioEngine()
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.channelCount > 0 else {
                phase = .unavailable("No microphone is available.")
                return
            }
            input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tapBlock(for: request) { [weak self] level in
                Task { @MainActor in self?.level = level }
            })
            engine.prepare()
            try engine.start()

            self.engine = engine
            self.request = request
            phase = .listening

            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let text = result?.bestTranscription.formattedString
                let isFinal = result?.isFinal ?? false
                let failed = error != nil
                Task { @MainActor in
                    guard let self else { return }
                    if let text { self.transcript = text }
                    if isFinal || failed { self.stop() }
                }
            }
        } catch {
            stop()
            phase = .unavailable("Couldn't start listening.")
        }
    }

    func stop() {
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.finish()
        engine = nil
        request = nil
        task = nil
        level = 0
        if phase == .listening {
            phase = .idle
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Built outside the main actor: the tap runs on the audio thread.
    private nonisolated static func tapBlock(
        for request: SFSpeechAudioBufferRecognitionRequest,
        onLevel: @escaping @Sendable (Double) -> Void
    ) -> AVAudioNodeTapBlock {
        nonisolated(unsafe) let request = request
        return { buffer, _ in
            request.append(buffer)
            guard let samples = buffer.floatChannelData?[0] else { return }
            let count = Int(buffer.frameLength)
            guard count > 0 else { return }
            var sum: Float = 0
            for index in 0..<count {
                sum += samples[index] * samples[index]
            }
            let rms = sqrt(sum / Float(count))
            onLevel(min(Double(rms) * 12, 1))
        }
    }

    private static func requestSpeechAccess() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return true
        case .denied, .restricted: return false
        default:
            return await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { status in
                    continuation.resume(returning: status == .authorized)
                }
            }
        }
    }
}

struct VoiceSearchSheet: View {
    let model: RemoteViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var transcriber = SpeechTranscriber()

    private var transcript: String {
        transcriber.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                RoomBackground()

                VStack(spacing: Spacing.xl) {
                    Spacer(minLength: 0)

                    micButton

                    VStack(spacing: Spacing.s) {
                        Text(headline)
                            .font(Typography.display(.title3))
                            .foregroundStyle(Palette.cream)
                            .multilineTextAlignment(.center)
                            .contentTransition(.opacity)
                            .accessibilityIdentifier("voice-transcript")
                        Text(detail)
                            .font(Typography.caption)
                            .foregroundStyle(Palette.mist)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, Spacing.l)

                    Spacer(minLength: 0)

                    VStack(spacing: Spacing.m) {
                        PrimaryActionButton(
                            title: "Type on \(model.device.name)",
                            systemImage: "text.cursor",
                            isEnabled: !transcript.isEmpty
                        ) {
                            transcriber.stop()
                            let text = transcript
                            Task {
                                await model.sendText(text)
                                dismiss()
                            }
                        }
                        .accessibilityIdentifier("voice-send")

                        if model.supports(.search) {
                            SecondaryActionButton(title: "Open search on the TV", systemImage: "magnifyingglass") {
                                model.press(.search)
                            }
                        }
                    }
                }
                .padding(Spacing.xl)
            }
            .navigationTitle("Voice")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        transcriber.stop()
                        dismiss()
                    }
                    .foregroundStyle(Palette.mist)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Palette.ink)
        .task { await transcriber.start() }
        .onDisappear { transcriber.stop() }
    }

    private var headline: String {
        switch transcriber.phase {
        case .listening where transcript.isEmpty: "Listening…"
        case .denied: "Microphone is off"
        case .unavailable: "Voice isn't available"
        default: transcript.isEmpty ? "Tap to speak" : "“\(transcript)”"
        }
    }

    private var detail: String {
        switch transcriber.phase {
        case .denied(let message), .unavailable(let message):
            return message
        case .listening:
            return transcriber.isOnDevice
                ? "Say a title, a show or a channel. Recognized on this iPhone."
                : "Say a title, a show or a channel. Recognized by Apple's speech service."
        case .idle:
            return "Pick a search field on the TV, then send what you said."
        }
    }

    private var micButton: some View {
        let isListening = transcriber.phase == .listening
        return Button {
            if isListening {
                transcriber.stop()
            } else {
                Task { await transcriber.start() }
            }
        } label: {
            ZStack {
                Circle()
                    .stroke(Palette.gold.opacity(isListening ? 0.35 : 0.12), lineWidth: 1)
                    .frame(width: 150, height: 150)
                    .scaleEffect(reduceMotion ? 1 : 1 + transcriber.level * 0.25)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: transcriber.level)
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Palette.gold.opacity(isListening ? 0.32 : 0.12), .clear],
                            center: .center,
                            startRadius: 4,
                            endRadius: 80
                        )
                    )
                    .frame(width: 150, height: 150)
                Circle()
                    .fill(
                        LinearGradient(
                            colors: isListening ? [Palette.gold, Palette.goldDeep] : [Palette.velvetHi, Palette.velvet],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 92, height: 92)
                    .overlay { Circle().strokeBorder(Palette.hairlineStrong, lineWidth: 1) }
                Image(systemName: isListening ? "waveform" : "mic.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(isListening ? Palette.ink : Palette.gold)
                    .symbolEffect(.variableColor.iterative, isActive: isListening && !reduceMotion)
            }
        }
        .buttonStyle(DepthButtonStyle(scale: 0.96))
        .accessibilityLabel(isListening ? "Stop listening" : "Start listening")
        .accessibilityIdentifier("voice-mic")
    }
}
