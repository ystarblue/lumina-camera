import AVFoundation
import Foundation

@MainActor
final class VoiceCoachService {
    private let synthesizer = AVSpeechSynthesizer()
    private var lastText = ""
    private var lastSpokenAt = Date.distantPast

    func speak(_ text: String, enabled: Bool, force: Bool = false) {
        guard enabled, !text.isEmpty else { return }
        let now = Date()
        if !force, text == lastText, now.timeIntervalSince(lastSpokenAt) < 4.5 {
            return
        }

        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        utterance.rate = 0.52
        utterance.pitchMultiplier = 1.03
        utterance.volume = 0.92

        lastText = text
        lastSpokenAt = now
        synthesizer.speak(utterance)
    }

    func stop() {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }
}
