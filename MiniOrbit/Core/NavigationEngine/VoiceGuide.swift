import AVFoundation

@MainActor
protocol SpeechOutput: AnyObject {
    /// `interrupting` 為 false 時排在目前播報之後，不打斷轉彎指示。
    func speak(_ text: String, interrupting: Bool)
    func stop()
}

@MainActor
final class VoiceGuide: NSObject, SpeechOutput {
    private let synthesizer = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String, interrupting: Bool) {
        let session = AVAudioSession.sharedInstance()
        // 播報時壓低音樂，並暫停 Podcast 等語音內容。設定失敗仍嘗試播報。
        try? session.setCategory(
            .playback,
            mode: .voicePrompt,
            options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers]
        )
        try? session.setActive(true)

        // 新指示比播到一半的舊指示重要。
        if interrupting { synthesizer.stopSpeaking(at: .immediate) }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-TW")
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func releaseAudio() {
        guard !synthesizer.isSpeaking else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

extension VoiceGuide: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.releaseAudio() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.releaseAudio() }
    }
}
