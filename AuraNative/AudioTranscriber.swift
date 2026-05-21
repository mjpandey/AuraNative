import Foundation
import Speech
import AVFoundation

class AudioTranscriber: ObservableObject {
    @Published var isListening = false
    @Published var currentTranscript = ""
    @Published var aiHint = ""
    @Published var isProcessingHint = false
    @Published var isDictationOnly = false
    
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()
    
    // Timer to batch text sending
    private var silenceTimer: Timer?
    private var lastProcessedTranscriptLength = 0
    private var currentResume = ""
    private var currentJobDescription = ""
    private var lastFullPrompt = ""
    private var preferLocalModel = false
    private var localModelName = "deepseek-coder:1.3b"
    var startTime: Date?
    
    func requestAuthorization(completion: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { authStatus in
            DispatchQueue.main.async {
                switch authStatus {
                case .authorized:
                    AppLogger.shared.log("Speech recognition authorized")
                    completion(true)
                case .denied:
                    AppLogger.shared.log("Speech recognition explicitly denied by user.")
                    completion(false)
                case .restricted:
                    AppLogger.shared.log("Speech recognition restricted on this device.")
                    completion(false)
                case .notDetermined:
                    AppLogger.shared.log("Speech recognition not yet determined.")
                    completion(false)
                @unknown default:
                    AppLogger.shared.log("Speech recognition unknown authorization state.")
                    completion(false)
                }
            }
        }
    }
    
    func startListening(apiKey: String, systemPrompt: String, modelName: String, resume: String = "", jobDescription: String = "", preferLocal: Bool = false, localModel: String = "deepseek-coder:1.3b", dictationOnly: Bool = false) {
        if audioEngine.isRunning {
            AppLogger.shared.log("Audio engine already running. Requesting stop first.")
            stopListening()
            // Small delay to ensure engine cleanup
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self.startListening(apiKey: apiKey, systemPrompt: systemPrompt, modelName: modelName, resume: resume, jobDescription: jobDescription, preferLocal: preferLocal, localModel: localModel, dictationOnly: dictationOnly)
            }
            return
        }
        
        self.isDictationOnly = dictationOnly
        
        self.currentResume = resume
        self.currentJobDescription = jobDescription
        self.preferLocalModel = preferLocal
        self.localModelName = localModel
        
        do {
            try startAudioEngine(apiKey: apiKey, systemPrompt: systemPrompt, modelName: modelName)
            isListening = true
            AppLogger.shared.log("Successfully started audio engine and speech recognition.")
        } catch {
            AppLogger.shared.log("CRITICAL: Failed to start audio engine: \(error.localizedDescription)")
            stopListening()
        }
    }
    
    func stopListening() {
        AppLogger.shared.log("Stopping audio engine...")
        
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        
        recognitionRequest = nil
        recognitionTask = nil
        
        DispatchQueue.main.async {
            self.isListening = false
            self.currentTranscript = ""
            self.aiHint = ""
            self.lastProcessedTranscriptLength = 0
        }
        AppLogger.shared.log("Audio engine stopped and cleaned up.")
    }
    
    private func startAudioEngine(apiKey: String, systemPrompt: String, modelName: String) throws {
        recognitionTask?.cancel()
        self.recognitionTask = nil
        
        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        guard let recognitionRequest = recognitionRequest else {
            throw NSError(domain: "AuraError", code: 1, userInfo: [NSLocalizedDescriptionKey: "Unable to create speech recognition request"])
        }
        
        recognitionRequest.shouldReportPartialResults = true
        
        let inputNode = audioEngine.inputNode
        
        // Safety: Always remove tap before installing a new one
        inputNode.removeTap(onBus: 0)
        
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        
        // Safety: Check if the format is valid for the tap
        if recordingFormat.sampleRate == 0 {
            throw NSError(domain: "AuraError", code: 2, userInfo: [NSLocalizedDescriptionKey: "Invalid audio format (sample rate is 0)"])
        }
        
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { (buffer, when) in
            self.recognitionRequest?.append(buffer)
        }
        
        audioEngine.prepare()
        try audioEngine.start()
        
        recognitionTask = speechRecognizer?.recognitionTask(with: recognitionRequest) { [weak self] (result, error) in
            guard let self = self else { return }
            
            var isFinal = false
            
            if let result = result {
                AppLogger.shared.log("SFSpeech Results: '\(result.bestTranscription.formattedString)' (final: \(result.isFinal))")
                DispatchQueue.main.async {
                    self.currentTranscript = result.bestTranscription.formattedString
                    
                    if !self.isDictationOnly {
                        self.resetSilenceTimer(apiKey: apiKey, systemPrompt: systemPrompt, modelName: modelName)
                    }
                }
                isFinal = result.isFinal
            }
            
            if let error = error {
                AppLogger.shared.log("Speech recognition error: \(error.localizedDescription)")
            }
            
            if error != nil || isFinal {
                // Use the shared stop method to ensure consistent cleanup
                DispatchQueue.main.async {
                    self.stopListening()
                }
            }
        }
    }
    
    private func resetSilenceTimer(apiKey: String, systemPrompt: String, modelName: String) {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.processTranscriptChunk(apiKey: apiKey, systemPrompt: systemPrompt, modelName: modelName, resume: self.currentResume, jobDescription: self.currentJobDescription)
        }
    }
    
    func forceProcess(apiKey: String, systemPrompt: String, modelName: String, resume: String = "", jobDescription: String = "", preferLocal: Bool = false, localModel: String = "deepseek-coder:1.3b") {
        silenceTimer?.invalidate()
        self.preferLocalModel = preferLocal
        self.localModelName = localModel
        processTranscriptChunk(apiKey: apiKey, systemPrompt: systemPrompt, modelName: modelName, resume: resume, jobDescription: jobDescription, isForced: true)
    }
    
    private func processTranscriptChunk(apiKey: String, systemPrompt: String, modelName: String, resume: String, jobDescription: String, isForced: Bool = false) {
        let textToSend = currentTranscript.dropFirst(lastProcessedTranscriptLength).trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Remove the word count limit when triggered by silence timer or forced.
        // If the user has been silent for 2.5s, we should process whatever they said.
        if textToSend.isEmpty { return }
        
        AppLogger.shared.log("Processing audio chunk (\(isForced ? "Forced" : "Auto")): '\(textToSend)'")
        lastProcessedTranscriptLength = currentTranscript.count
        self.startTime = Date()
        
        DispatchQueue.main.async {
            self.isProcessingHint = true
            self.aiHint = ""
        }
        
        var context = ""
        if !resume.isEmpty {
            context += "\n[USER RESUME]:\n\(resume)\n"
        }
        if !jobDescription.isEmpty {
            context += "\n[JOB DESCRIPTION]:\n\(jobDescription)\n"
        }

        let fullPrompt = InterviewPatterns.generatePrompt(
            transcript: textToSend, 
            resume: resume, 
            jd: jobDescription, 
            systemPrompt: systemPrompt
        )
        
        AppLogger.shared.log("FULL AUDIO PROMPT:\n\(fullPrompt)")
        self.lastFullPrompt = fullPrompt
        
        if preferLocalModel {
            sendTextToOllama(prompt: fullPrompt, localModel: localModelName)
        } else {
            sendTextToGemini(prompt: fullPrompt, apiKey: apiKey, modelName: modelName)
        }
    }
    
    private func sendTextToGemini(prompt: String, apiKey: String, modelName: String) {
        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(modelName):streamGenerateContent?key=\(apiKey)")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        
        let body: [String: Any] = [
            "contents": [
                [
                    "parts": [
                        ["text": prompt]
                    ]
                ]
            ],
            "generationConfig": [
                "topP": 1.0,
                "thinking_config": [
                    "thinking_level": "HIGH"
                ]
            ]
        ]
        
        guard let httpBody = try? JSONSerialization.data(withJSONObject: body) else {
            DispatchQueue.main.async { self.isProcessingHint = false }
            return
        }
        request.httpBody = httpBody
        
        let session = URLSession(configuration: .default, delegate: AudioStreamingDelegate(transcriber: self, isFallback: false), delegateQueue: nil)
        let task = session.dataTask(with: request)
        task.resume()
    }
    
    func sendTextToOllama(prompt: String, localModel: String) {
        AppLogger.shared.log("SENDING TO OLLAMA (Audio) (\(localModel)) at http://localhost:11434")
        
        let url = URL(string: "http://localhost:11434/api/generate")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        
        let body: [String: Any] = [
            "model": localModel,
            "prompt": prompt,
            "stream": true
        ]
        
        guard let httpBody = try? JSONSerialization.data(withJSONObject: body) else {
            DispatchQueue.main.async { self.isProcessingHint = false }
            return
        }
        request.httpBody = httpBody
        
        let session = URLSession(configuration: .default, delegate: AudioStreamingDelegate(transcriber: self, isFallback: true), delegateQueue: nil)
        let task = session.dataTask(with: request)
        task.resume()
    }
    
    func triggerFallback() {
        if !self.lastFullPrompt.isEmpty {
            let fallbackModel = UserDefaults.standard.string(forKey: "localModelName") ?? "deepseek-coder:1.3b"
            self.sendTextToOllama(prompt: self.lastFullPrompt, localModel: fallbackModel)
        }
    }
}

class AudioStreamingDelegate: NSObject, URLSessionDataDelegate {
    weak var transcriber: AudioTranscriber?
    var isFallback: Bool
    
    init(transcriber: AudioTranscriber, isFallback: Bool) {
        self.transcriber = transcriber
        self.isFallback = isFallback
    }
    
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let httpResponse = response as? HTTPURLResponse, !isFallback {
            if httpResponse.statusCode == 429 || httpResponse.statusCode >= 500 {
                AppLogger.shared.log("Gemini Audio API Error (\(httpResponse.statusCode)). Triggering Ollama fallback...")
                transcriber?.triggerFallback()
                completionHandler(.cancel)
                return
            }
        }
        completionHandler(.allow)
    }
    
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let transcriber = transcriber else { return }
        let str = String(decoding: data, as: UTF8.self)
        
        if !isFallback && str.contains("\"error\":") && !str.hasPrefix("data:") {
            AppLogger.shared.log("Gemini Audio Error JSON detected. Triggering Ollama fallback...")
            transcriber.triggerFallback()
            return
        }
        
        let textKey = isFallback ? "\"response\":\"" : "\"text\": \""
        let blocks = str.components(separatedBy: textKey)
        
        if blocks.count > 1 {
            for i in 1..<blocks.count {
                let block = blocks[i]
                if let endRange = block.range(of: "\"") {
                    let text = String(block[..<endRange.lowerBound])
                    let unescaped = self.unescapeJSONString(text)
                    
                    DispatchQueue.main.async {
                        transcriber.aiHint += unescaped
                    }
                }
            }
        }
    }
    
    private func unescapeJSONString(_ input: String) -> String {
        var result = input
            .replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\\"", with: "\"")
            .replacingOccurrences(of: "\\\\", with: "\\")
            .replacingOccurrences(of: "\\t", with: "\t")
            .replacingOccurrences(of: "\\r", with: "\r")
        
        let pattern = "\\\\u([0-9a-fA-F]{4})"
        if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
            let nsString = result as NSString
            let matches = regex.matches(in: result, options: [], range: NSRange(location: 0, length: nsString.length))
            
            for match in matches.reversed() {
                let hexString = nsString.substring(with: match.range(at: 1))
                if let charCode = UInt32(hexString, radix: 16),
                   let unicodeChar = UnicodeScalar(charCode) {
                    result = (result as NSString).replacingCharacters(in: match.range, with: String(unicodeChar))
                }
            }
        }
        return result
    }
    
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = error, !isFallback {
            AppLogger.shared.log("Network Error (Audio): \(error.localizedDescription). Triggering Ollama fallback...")
            transcriber?.triggerFallback()
        } else {
            let duration = Date().timeIntervalSince(transcriber?.startTime ?? Date())
            let finalOutput = transcriber?.aiHint ?? ""
            AppLogger.shared.log("AUDIO ANALYSIS COMPLETE (\(isFallback ? "Local" : "Cloud"))")
            AppLogger.shared.log("Duration: \(String(format: "%.2f", duration))s")
            AppLogger.shared.log("Response Content:\n\(finalOutput)\n" + String(repeating: "-", count: 20))
            
            DispatchQueue.main.async {
                guard let transcriber = self.transcriber else { return }
                transcriber.isProcessingHint = false
                
                if transcriber.aiHint.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().contains("CONTINUING") {
                    transcriber.aiHint = ""
                }
            }
        }
    }
}
