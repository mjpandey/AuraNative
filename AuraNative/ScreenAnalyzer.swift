import Foundation
import AppKit

enum AnalysisMode {
    case dsa
    case analyst
}

class ScreenAnalyzer: ObservableObject {
    @Published var isAnalyzing = false
    @Published var solution = ""
    @Published var isHidingForCapture = false
    
    // Fallback context storage
    private var lastPrompt: String = ""
    private var lastBase64Image: String? = nil
    private var lastMode: AnalysisMode = .analyst
    var startTime: Date?
    
    func analyzeScreen(apiKey: String, mode: AnalysisMode, language: String, modelName: String, resume: String = "", jd: String = "", preferLocal: Bool = false, localModel: String = "deepseek-coder:1.3b") {
        let systemPrompt = InterviewPatterns.defaultSystemPrompt 
        self.lastMode = mode
        DispatchQueue.main.async {
            self.isAnalyzing = true
            self.solution = ""
            self.isHidingForCapture = true
            
            self.lastPrompt = systemPrompt
            self.startTime = Date()
            
            if preferLocal {
                AppLogger.shared.log("Starting LOCAL screen analysis (\(localModel))...")
            } else {
                AppLogger.shared.log("Starting CLOUD screen analysis with model: \(modelName)...")
            }
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                guard let image = self.captureScreen() else {
                    self.isHidingForCapture = false
                    self.failVerification("Failed to capture screen. Ensure permissions are granted.")
                    return
                }
                
                self.isHidingForCapture = false
                
                guard let base64Image = self.convertToBase64(image: image) else {
                    AppLogger.shared.log("Error: Failed to process screenshot image.")
                    self.failVerification("Failed to process the screenshot image.")
                    return
                }
                
                
                self.lastBase64Image = base64Image // Store for potential fallback
                
                let structuredPrompt: String
                switch mode {
                case .dsa:
                    structuredPrompt = InterviewPatterns.generateDSAPrompt(resume: resume, jd: jd)
                case .analyst:
                    structuredPrompt = InterviewPatterns.generateAnalystPrompt(resume: resume, jd: jd)
                }
                
                AppLogger.shared.log("Screen captured and converted to Base64 length: \(base64Image.count)")
                
                if preferLocal {
                    self.sendToOllama(prompt: structuredPrompt, base64Image: self.lastBase64Image, localModel: localModel)
                } else {
                    self.sendToGemini(base64Image: base64Image, apiKey: apiKey, prompt: structuredPrompt, modelName: modelName)
                }
            }
        }
    }
    
    private func captureScreen() -> NSImage? {
        if #available(macOS 10.15, *) {
            if !CGPreflightScreenCaptureAccess() {
                AppLogger.shared.log("Permission Error: Screen Recording permission NOT granted.")
                CGRequestScreenCaptureAccess()
                return nil
            }
        }

        let timestamp = Int(Date().timeIntervalSince1970)
        let tempPath = "/tmp/aura_capture_\(timestamp).jpg"
        
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-t", "jpg", tempPath]
        
        do {
            try process.run()
            process.waitUntilExit()
            
            if FileManager.default.fileExists(atPath: tempPath) {
                if let data = try? Data(contentsOf: URL(fileURLWithPath: tempPath)),
                   let image = NSImage(data: data) {
                    try? FileManager.default.removeItem(atPath: tempPath)
                    AppLogger.shared.log("Screen captured successfully via screencapture utility.")
                    return image
                }
            }
        } catch {
            AppLogger.shared.log("Process Error: Failed to run screencapture: \(error.localizedDescription)")
        }
        
        let mainDisplay = CGMainDisplayID()
        guard let imageRef = CGDisplayCreateImage(mainDisplay) else { 
            AppLogger.shared.log("Critical Error: All capture methods failed.")
            return nil 
        }
        return NSImage(cgImage: imageRef, size: NSZeroSize)
    }
    
    private func convertToBase64(image: NSImage) -> String? {
        guard let tiffData = image.tiffRepresentation,
              let bitmapImage = NSBitmapImageRep(data: tiffData),
              let jpegData = bitmapImage.representation(using: .jpeg, properties: [.compressionFactor: 0.7]) else {
            return nil
        }
        return jpegData.base64EncodedString()
    }
    
    private func sendToGemini(base64Image: String, apiKey: String, prompt: String, modelName: String) {
        AppLogger.shared.log("FULL SCREEN PROMPT:\n\(prompt)")
        
        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(modelName):streamGenerateContent?key=\(apiKey)")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        
        let body: [String: Any] = [
            "contents": [
                [
                    "parts": [
                        ["text": prompt],
                        [
                            "inline_data": ["mime_type": "image/jpeg", "data": base64Image]
                        ]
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
            failVerification("Failed to serialize request.")
            return
        }
        request.httpBody = httpBody
        
        let session = URLSession(configuration: .default, delegate: StreamingDelegate(analyzer: self, isFallback: false), delegateQueue: nil)
        let task = session.dataTask(with: request)
        task.resume()
    }
    
    func sendFollowup(question: String, apiKey: String, modelName: String, preferLocal: Bool, localModel: String = "deepseek-coder:1.3b") {
        let lastSolution = self.solution
        let followUpPrompt = """
        PREVIOUS CONTEXT (LAST ANSWER PROVIDED):
        \(lastSolution)
        
        NEW USER QUESTION/FOLLOW-UP:
        "\(question)"
        
        TASK:
        Address the user's follow-up question based on the previous context. Maintain the same senior technical persona.
        """
        
        DispatchQueue.main.async {
            self.isAnalyzing = true
            self.solution = "" // Clear to show new result
            self.startTime = Date()
        }
        
        if preferLocal {
            sendToOllama(prompt: followUpPrompt, base64Image: nil, localModel: localModel)
        } else {
            let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(modelName):streamGenerateContent?key=\(apiKey)")!
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.addValue("application/json", forHTTPHeaderField: "Content-Type")
            
            let body: [String: Any] = [
                "contents": [
                    ["parts": [["text": followUpPrompt]]]
                ]
            ]
            
            guard let httpBody = try? JSONSerialization.data(withJSONObject: body) else { return }
            request.httpBody = httpBody
            
            let session = URLSession(configuration: .default, delegate: StreamingDelegate(analyzer: self, isFallback: false), delegateQueue: nil)
            let task = session.dataTask(with: request)
            task.resume()
        }
    }
    
    func sendToOllama(prompt: String, base64Image: String?, localModel: String) {
        AppLogger.shared.log("SENDING TO OLLAMA (Model: \(localModel)) at http://localhost:11434")
        
        DispatchQueue.main.async { self.solution = "" }

        let url = URL(string: "http://localhost:11434/api/generate")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        
        var body: [String: Any] = [
            "model": localModel,
            "prompt": prompt,
            "stream": true
        ]
        
        if let image = base64Image {
            body["images"] = [image]
        }
        
        guard let httpBody = try? JSONSerialization.data(withJSONObject: body) else {
            failVerification("Failed to serialize Ollama request.")
            return
        }
        request.httpBody = httpBody
        
        let session = URLSession(configuration: .default, delegate: StreamingDelegate(analyzer: self, isFallback: true), delegateQueue: nil)
        let task = session.dataTask(with: request)
        task.resume()
    }
    
    func triggerFallback() {
        let localModelName = UserDefaults.standard.string(forKey: "localModelName") ?? "deepseek-coder:1.3b"
        
        // Re-generate the full structured prompt for Ollama based on last mode
        let structuredPrompt: String
        let resume = UserDefaults.standard.string(forKey: "userResume") ?? ""
        let jd = UserDefaults.standard.string(forKey: "jobDescription") ?? ""
        
        switch self.lastMode {
        case .dsa:
            structuredPrompt = InterviewPatterns.generateDSAPrompt(resume: resume, jd: jd)
        case .analyst:
            structuredPrompt = InterviewPatterns.generateAnalystPrompt(resume: resume, jd: jd)
        }
        
        self.sendToOllama(prompt: structuredPrompt, base64Image: self.lastBase64Image, localModel: localModelName)
    }
    
    func failVerification(_ message: String) {
        DispatchQueue.main.async {
            self.isAnalyzing = false
            self.solution = message
        }
    }
}

class StreamingDelegate: NSObject, URLSessionDataDelegate {
    weak var analyzer: ScreenAnalyzer?
    var isFallback: Bool
    
    init(analyzer: ScreenAnalyzer, isFallback: Bool) {
        self.analyzer = analyzer
        self.isFallback = isFallback
    }
    
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let httpResponse = response as? HTTPURLResponse, !isFallback {
            // Check for 429 (Too Many Requests), 503 (Overloaded), or 500
            if httpResponse.statusCode == 429 || httpResponse.statusCode >= 500 {
                AppLogger.shared.log("Gemini API Error (\(httpResponse.statusCode)). Triggering Ollama fallback...")
                analyzer?.triggerFallback()
                completionHandler(.cancel)
                return
            }
        }
        completionHandler(.allow)
    }
    
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let analyzer = analyzer else { return }
        let str = String(decoding: data, as: UTF8.self)
        
        if !isFallback {
            AppLogger.shared.log("RAW CHUNK: \(str)")
        }
        
        if !isFallback && str.contains("\"error\":") && !str.hasPrefix("data:") {
            AppLogger.shared.log("Gemini Error JSON detected. Triggering Ollama fallback...")
            analyzer.triggerFallback()
            return
        }

        // Handle Ollama format vs Gemini format
        let textKey = isFallback ? "\"response\":\"" : "\"text\": \""
        let blocks = str.components(separatedBy: textKey)
        
        if blocks.count > 1 {
            for i in 1..<blocks.count {
                let block = blocks[i]
                if let endRange = block.range(of: "\"") {
                    let text = String(block[..<endRange.lowerBound])
                    let unescaped = self.unescapeJSONString(text)
                    DispatchQueue.main.async { analyzer.solution += unescaped }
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
        
        // Handle Unicode escapes like \u003c
        let pattern = "\\\\u([0-9a-fA-F]{4})"
        if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
            let nsString = result as NSString
            let matches = regex.matches(in: result, options: [], range: NSRange(location: 0, length: nsString.length))
            
            for match in matches.reversed() { // Process reverse to maintain index integrity
                let hexString = nsString.substring(with: match.range(at: 1))
                if let charCode = UInt32(hexString, radix: 16),
                   let unicodeChar = UnicodeScalar(charCode) {
                    result = (result as NSString).replacingCharacters(in: match.range, with: String(unicodeChar))
                }
            }
        }
        if result != input {
            AppLogger.shared.log("DECODED CONTENT: '\(input.prefix(100))' -> '\(result.prefix(100))'")
        }
        return result
    }
    
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = error, !isFallback {
            AppLogger.shared.log("Network Error: \(error.localizedDescription). Triggering Ollama fallback...")
            analyzer?.triggerFallback()
        } else {
            let duration = Date().timeIntervalSince(analyzer?.startTime ?? Date())
            let finalOutput = analyzer?.solution ?? ""
            AppLogger.shared.log("ANALYSIS COMPLETE (\(isFallback ? "Local" : "Cloud"))")
            AppLogger.shared.log("Duration: \(String(format: "%.2f", duration))s")
            AppLogger.shared.log("Response Content:\n\(finalOutput)\n" + String(repeating: "-", count: 20))
            
            DispatchQueue.main.async { self.analyzer?.isAnalyzing = false }
        }
    }
}
