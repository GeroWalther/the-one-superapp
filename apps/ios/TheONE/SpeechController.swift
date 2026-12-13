import AVFoundation
import CryptoKit
import Observation
import Speech

/// Voice in and out, entirely on-device.
///
/// `SFSpeechRecognizer` with `requiresOnDeviceRecognition` keeps audio off
/// Apple's servers, which matters for a platform where members describe medical
/// and financial situations out loud. It is required, never just preferred:
/// where this iPhone cannot recognise the language on the device, nothing is
/// recorded and the member types instead (owner's decision, 12 Dec 2026).
@MainActor
@Observable
final class SpeechController: NSObject {
    var transcript = ""
    var isListening = false
    var isSpeaking = false
    var permissionDenied = false
    /// This iPhone cannot recognise the member's language on the device itself:
    /// nothing was recorded, the app asks them to type instead.
    var onDeviceUnavailable = false


    private var recogniser: SFSpeechRecognizer?
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    nonisolated(unsafe) private let synthesiser = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesiser.delegate = self
    }

    private var hasAsked = false

    /// Asks once, the first time the member actually reaches for the mic.
    func requestPermissionsIfNeeded() async {
        guard !hasAsked else { return }
        hasAsked = true

        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        let microphone = await AVAudioApplication.requestRecordPermission()

        permissionDenied = speech != .authorized || !microphone
    }

    func startListening() {
        guard !isListening else { return }
        // The member is about to speak: no voice talks over them.
        Self.current?.stopSpeaking()
        // Listening follows the phone's language, so a Japanese member is
        // understood in Japanese; English where the phone's is not supported.
        let recogniser = SFSpeechRecognizer(locale: Locale(identifier: MemberLanguage.tag))
            ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        guard let recogniser, recogniser.isAvailable else { return }
        // Private or not at all: the audio never goes to Apple's servers.
        guard recogniser.supportsOnDeviceRecognition else {
            onDeviceUnavailable = true
            return
        }
        self.recogniser = recogniser

        stopSpeaking()
        transcript = ""

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            // Keeps the audio on the phone, always.
            request.requiresOnDeviceRecognition = true
            self.request = request

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(buffer)
            }

            engine.prepare()
            try engine.start()
            isListening = true

            task = recogniser.recognitionTask(with: request) { [weak self] result, error in
                guard let self else { return }
                Task { @MainActor in
                    if let result {
                        self.transcript = result.bestTranscription.formattedString
                    }
                    if error != nil || result?.isFinal == true {
                        self.stopListening()
                    }
                }
            }
        } catch {
            stopListening()
        }
    }

    func stopListening() {
        guard isListening || engine.isRunning else { return }

        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        isListening = false

        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Speaks `text` in the warmest voice installed for the member's language.
    ///
    /// `respectSilentSwitch` is for speech the member did not ask for, such as
    /// the greeting at launch: with the phone on silent it stays quiet, so the
    /// app never talks out loud in a meeting.
    /// Reads `text` aloud in the voice of the language it is written in, so a
    /// reply in Japanese is spoken by a Japanese voice.
    func speak(_ text: String, respectSilentSwitch: Bool = false) {
        guard !text.isEmpty else { return }
        // TheONE has one voice: whoever spoke before (the greeting, an area's
        // question, James in the conversation) falls silent, so two voices
        // never talk over each other.
        if let other = Self.current, other !== self { other.stopSpeaking() }
        Self.current = self
        stopSpeaking()
        isSpeaking = true

        // Only James' (or Joana's) own voice, never the phone's: the owner
        // wants his voice every time (2026-12-12). A failed try is tried once
        // more; if it still does not come, James stays quiet and the reply is
        // on screen. A newer `speak` or a `stop` makes an older one give way.
        let turn = UUID()
        currentTurn = turn
        Task { @MainActor in
            // A short sentence kept on the phone plays at once; anything else
            // is streamed, so the first words come after about a second.
            if Self.cachedClip(for: text, speaker: self.speaker) == nil,
               await self.stream(text, turn: turn, respectSilentSwitch: respectSilentSwitch) {
                return
            }
            for _ in 0..<2 {
                guard self.currentTurn == turn else { return }
                if let audio = await Self.cloudVoice(for: text, speaker: self.speaker) {
                    guard self.currentTurn == turn else { return }
                    self.play(audio, respectSilentSwitch: respectSilentSwitch)
                    return
                }
            }
            if self.currentTurn == turn { self.isSpeaking = false }
        }
    }

    /// Who is talking: the personal secretary in TheONE OFFICE has her own
    /// voice; everywhere else TheONE POWER AI speaks.
    var speaker = "powerai"

    /// The voice that spoke last, anywhere in the app.
    private static weak var current: SpeechController?

    /// Which `speak` is current; an older one finishing late stays quiet.
    private var currentTurn: UUID?
    private var player: AVAudioPlayer?
    private var streamPlayer: VoiceStreamPlayer?

    /// Short sentences said again and again (Joana's hello in TheONE OFFICE)
    /// are kept on the phone, so they play the moment they are needed
    /// instead of waiting for the server (owner, 2026-12-13).
    private static func cacheURL(for text: String, speaker: String) -> URL? {
        guard text.count <= 160 else { return nil }
        let digest = SHA256.hash(data: Data("\(speaker)|\(text)".utf8)).map { String(format: "%02x", $0) }.joined()
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("voice", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(digest + ".mp3")
    }

    private static func cachedClip(for text: String, speaker: String) -> Data? {
        guard let url = cacheURL(for: text, speaker: speaker), let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        return data
    }

    /// Plays the voice while it is being made. True once sound has started
    /// (or this turn was stopped); false when nothing came, and the whole
    /// recording is then fetched the usual way.
    private func stream(_ text: String, turn: UUID, respectSilentSwitch: Bool) async -> Bool {
        guard let request = await APIClient.shared.voiceStreamRequest(text: text, speaker: speaker) else { return false }
        guard currentTurn == turn else { return true }
        do {
            try Self.activateSession(respectSilentSwitch: respectSilentSwitch)
        } catch {
            return false
        }
        let streamer = VoiceStreamPlayer()
        streamPlayer = streamer
        return await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            let answered = OnceFlag()
            streamer.play(request, onStart: {
                if answered.claim() { done.resume(returning: true) }
            }, onFinish: { played in
                if answered.claim() { done.resume(returning: played) }
                Task { @MainActor in
                    if self.streamPlayer === streamer, self.currentTurn == turn {
                        self.streamPlayer = nil
                        if played { self.isSpeaking = false }
                    }
                }
            })
        }
    }

    /// Fetches a short sentence ahead of time, so it is ready to play at once.
    static func prefetch(_ text: String, speaker: String) async {
        guard let url = cacheURL(for: text, speaker: speaker),
              !FileManager.default.fileExists(atPath: url.path) else { return }
        _ = await cloudVoice(for: text, speaker: speaker)
    }

    /// James' voice from the server, or nil when it does not come within 45 s.
    private static func cloudVoice(for text: String, speaker: String) async -> Data? {
        let cached = cacheURL(for: text, speaker: speaker)
        if let cached, let data = try? Data(contentsOf: cached), !data.isEmpty { return data }
        let audio = await fetchVoice(for: text, speaker: speaker)
        if let cached, let audio { try? audio.write(to: cached, options: .atomic) }
        return audio
    }

    private static func fetchVoice(for text: String, speaker: String) async -> Data? {
        guard await APIClient.shared.hasSession else { return nil }
        return await withTaskGroup(of: Data?.self) { group in
            group.addTask { try? await APIClient.shared.sendRaw("/voice/speak", method: "POST", body: ["text": text, "speaker": speaker]) }
            // James' warm voice takes about 9 s for 600 characters and up to
            // half a minute for the longest replies; the reply is on screen
            // meanwhile.
            group.addTask { try? await Task.sleep(for: .seconds(45)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    nonisolated private static func activateSession(respectSilentSwitch: Bool) throws {
        let session = AVAudioSession.sharedInstance()
        if respectSilentSwitch {
            try session.setCategory(.ambient, mode: .spokenAudio, options: .duckOthers)
        } else {
            try session.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        }
        try session.setActive(true)
    }

    /// Plays POWER AI's voice; on any trouble the phone speaks instead.
    private func play(_ audio: Data, respectSilentSwitch: Bool) {
        do {
            try Self.activateSession(respectSilentSwitch: respectSilentSwitch)
            let player = try AVAudioPlayer(data: audio)
            player.delegate = self
            self.player = player
            // Decoded and buffered before it starts, and started a moment
            // after the audio session woke up: the first word then begins
            // cleanly instead of catching for a split second.
            player.prepareToPlay()
            if !player.play(atTime: player.deviceCurrentTime + 0.15) { isSpeaking = false }
        } catch {
            isSpeaking = false
        }
    }

    /// The phone's own voice, in the language the words are written in.
    private func speakOnPhone(_ text: String, respectSilentSwitch: Bool) {
        // Waking the audio session and choosing a voice can take a moment;
        // done off the main thread, the screen stays answerable to the touch
        // while POWER AI speaks.
        let synthesiser = synthesiser
        Self.audio.async {
            do {
                try Self.activateSession(respectSilentSwitch: respectSilentSwitch)
            } catch {
                Task { @MainActor in self.isSpeaking = false }
                return
            }

            // Markdown stars are for the eye; the voice should not trip over them.
            let utterance = AVSpeechUtterance(string: text.replacingOccurrences(of: "**", with: ""))
            utterance.voice = Self.bestVoice(for: MemberLanguage.of(text))
            // A touch slower than the default reads as calm rather than hurried.
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
            synthesiser.speak(utterance)
        }
    }

    /// One line for everything audio, so speaking and stopping keep their order.
    private nonisolated static let audio = DispatchQueue(label: "theone.speech", qos: .userInitiated)

    /// The best voice on this phone for the language: Premium over Enhanced
    /// over the compact default, the member's own region first. Premium voices
    /// are a free download in Settings > Accessibility > Spoken Content.
    nonisolated static func bestVoice(for languageTag: String) -> AVSpeechSynthesisVoice? {
        // "zh-Hans" or "ja": only the language part decides which voices fit.
        let language = String(languageTag.split(separator: "-").first ?? "en").lowercased()
        // A tie goes to the phone's own region, so a Swiss phone hears Swiss
        // German rather than any German voice.
        let phone = MemberLanguage.tag
        let home = phone.lowercased().hasPrefix(language) ? phone : languageTag

        func score(_ voice: AVSpeechSynthesisVoice) -> Int {
            voice.quality.rawValue * 10 + (voice.language == home ? 1 : 0)
        }

        let candidates = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.lowercased().hasPrefix(language)
                && !$0.voiceTraits.contains(.isNoveltyVoice)
                && !$0.voiceTraits.contains(.isPersonalVoice)
        }
        return candidates.max { score($0) < score($1) }
            ?? AVSpeechSynthesisVoice(language: languageTag)
    }

    func stopSpeaking() {
        currentTurn = nil
        player?.stop()
        player = nil
        streamPlayer?.stop()
        streamPlayer = nil
        let synthesiser = synthesiser
        Self.audio.async {
            if synthesiser.isSpeaking { synthesiser.stopSpeaking(at: .immediate) }
        }
        isSpeaking = false
    }
}

extension SpeechController: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            if self.player === player {
                self.player = nil
                self.isSpeaking = false
            }
        }
    }
}

extension SpeechController: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        Task { @MainActor in self.isSpeaking = false }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        Task { @MainActor in self.isSpeaking = false }
    }
}

/// Answers a continuation exactly once, whichever callback comes first.
private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var used = false
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if used { return false }
        used = true
        return true
    }
}
