import AVFoundation
import Speech
import UIKit
import UserNotifications
import WebKit

/// Receives messages from the planner page: save, listen and remind.
@MainActor
final class PlannerBridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    weak var webView: WKWebView?

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var silence: Timer?
    private var heard = ""

    private var file: URL {
        URL.applicationSupportDirectory.appending(path: "planner.json")
    }

    // MARK: Start

    /// Hands the saved plan to the page before it runs.
    /// Launch arguments -demo YES, -tab and -cal are used by run-on-devices.sh.
    func startScript() -> String {
        let defaults = UserDefaults.standard
        var script = ""
        if defaults.bool(forKey: "demo") {
            var boot: [String: Any] = ["demo": true]
            for key in ["tab", "cal", "mode"] {
                if let value = defaults.string(forKey: key) { boot[key] = value }
            }
            if let data = try? JSONSerialization.data(withJSONObject: boot) {
                script += "window.DAYLARK_BOOT=\(String(decoding: data, as: UTF8.self));"
            }
        } else if let data = try? Data(contentsOf: file),
                  (try? JSONSerialization.jsonObject(with: data)) is [String: Any] {
            script += "window.DAYLARK_STATE=\(String(decoding: data, as: UTF8.self));"
        }
        return script
    }

    // MARK: Messages

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "save":
            if let text = body["data"] as? String { save(text) }
        case "listen":
            engine.isRunning ? finishListening() : startListening()
        case "remind":
            schedule(body["data"] as? [[String: Any]] ?? [])
        default:
            break
        }
    }

    /// Links open in the browser, never inside the planner.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, !url.isFileURL, url.scheme != "about" else {
            return decisionHandler(.allow)
        }
        UIApplication.shared.open(url)
        decisionHandler(.cancel)
    }

    /// iOS can end the page's process in the background. Reload with the latest saved plan.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        let content = webView.configuration.userContentController
        content.removeAllUserScripts()
        content.addUserScript(WKUserScript(source: startScript(), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        webView.reload()
    }

    private func save(_ text: String) {
        do {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            tell("Your last change could not be saved.")
        }
    }

    private func call(_ function: String, _ text: String) {
        guard let data = try? JSONEncoder().encode(text) else { return }
        webView?.evaluateJavaScript("window.\(function)(\(String(decoding: data, as: UTF8.self)))")
    }

    private func tell(_ text: String) { call("daylarkMsg", text) }

    // MARK: Speech

    private func startListening() {
        Task {
            guard await Self.speechAllowed(), await AVAudioApplication.requestRecordPermission() else {
                return tell("Allow the microphone and speech recognition in Settings to talk to Daylark.")
            }
            do { try listen() } catch {
                stopAudio()
                tell("Voice is not available right now. Type it instead.")
            }
        }
    }

    // Outside the main actor: the system answers on its own queue.
    private nonisolated static func speechAllowed() async -> Bool {
        await withCheckedContinuation { next in
            SFSpeechRecognizer.requestAuthorization { next.resume(returning: $0 == .authorized) }
        }
    }

    private func listen() throws {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), recognizer.isAvailable else {
            return tell("Voice is not available right now. Type it instead.")
        }
        heard = ""
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        self.request = request

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            stopAudio()
            return tell("No microphone was found. Type it instead.")
        }
        Self.tap(input, format: format, into: request)
        engine.prepare()
        try engine.start()
        tell("Listening. Tap the microphone again when you are done.")
        wait(6)

        task = Self.recognize(recognizer, request) { [weak self] text, ended in
            Task { @MainActor in
                guard let self, self.engine.isRunning else { return }
                if let text { self.heard = text; self.wait(1.8) }
                if ended { self.finishListening() }
            }
        }
    }

    // Both callbacks run on system queues, so they are made outside the main actor.
    private nonisolated static func tap(_ input: AVAudioInputNode, format: AVAudioFormat,
                                        into request: SFSpeechAudioBufferRecognitionRequest) {
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
    }

    private nonisolated static func recognize(_ recognizer: SFSpeechRecognizer, _ request: SFSpeechRecognitionRequest,
                                              _ update: @escaping @Sendable (String?, Bool) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            update(result?.bestTranscription.formattedString, error != nil || result?.isFinal == true)
        }
    }

    /// Stops after a pause in speech.
    private func wait(_ seconds: TimeInterval) {
        silence?.invalidate()
        silence = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.finishListening() }
        }
    }

    private func finishListening() {
        guard engine.isRunning else { return }
        stopAudio()
        call("daylarkHeard", heard)
    }

    private func stopAudio() {
        silence?.invalidate()
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        // Back to playback so the workout voice is audible.
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers)
    }

    // MARK: Reminders

    private func schedule(_ items: [[String: Any]]) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard !items.isEmpty else { return }
        let plan = items.compactMap { item -> (String, String, Double)? in
            guard let id = item["id"] as? String, let title = item["title"] as? String,
                  let at = item["at"] as? Double else { return nil }
            return (id, title, at)
        }
        Task {
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else {
                return tell("Allow notifications in Settings to get reminders.")
            }
            for (id, title, at) in plan {
                let delay = at - Date.now.timeIntervalSince1970
                guard delay > 1 else { continue }
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = "Starts in 10 minutes"
                content.sound = .default
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
                try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
        }
    }
}
