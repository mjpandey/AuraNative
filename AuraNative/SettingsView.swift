import SwiftUI
import AppKit

struct SettingsView: View {
    @AppStorage("apiKey") private var apiKey: String = ""
    @AppStorage("systemPrompt") private var systemPrompt: String = InterviewPatterns.defaultSystemPrompt
    @AppStorage("preferredLanguage") private var preferredLanguage: String = "Java"
    @AppStorage("appTransparency") private var appTransparency: Double = 0.9
    
    @AppStorage("selectedModel") private var selectedModel: String = "gemini-3-flash-preview"
    @AppStorage("localModelName") private var localModelName: String = "deepseek-coder:1.3b"
    @AppStorage("userResume") private var userResume: String = ""
    @AppStorage("jobDescription") private var jobDescription: String = ""
    @AppStorage("preferLocalModel") private var preferLocalModel: Bool = false
    
    @State private var testingConnection = false
    @State private var testStatus: String? = nil
    @State private var testSuccess = false
    
    let languages = ["Java", "Python", "C++", "JavaScript", "Go", "Swift", "C#", "Ruby"]
    let models = [
        "gemini-2.0-flash-exp",
        "gemini-1.5-flash",
        "gemini-1.5-pro",
        "gemini-3-flash-preview",
        "gemini-3.1-flash-lite-preview"
    ]
    
    var body: some View {
        ScrollView {
            Form {
                Section(header: Text("Routing Configuration")) {
                    Picker("Provider Mode", selection: $preferLocalModel) {
                        Text("Cloud (Gemini)").tag(false)
                        Text("Local (Ollama)").tag(true)
                    }
                    .pickerStyle(SegmentedPickerStyle())
                    .padding(.vertical, 8)
                }
                
                if preferLocalModel {
                    Section(header: Text("Local (Ollama) Settings")) {
                        TextField("Ollama Model Name", text: $localModelName)
                            .textFieldStyle(RoundedBorderTextFieldStyle())
                        Text("Default: deepseek-coder:1.3b. Ensure Ollama is running at http://localhost:11434")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                } else {
                    Section(header: Text("Cloud (Gemini) Settings")) {
                        Picker("Gemini Model", selection: $selectedModel) {
                            ForEach(models, id: \.self) {
                                Text($0)
                            }
                        }
                        SecureField("API Key", text: $apiKey)
                            .textFieldStyle(RoundedBorderTextFieldStyle())
                        Text("Requires a valid Gemini API key for cloud analysis.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                Section {
                    Button(action: testCurrentConnection) {
                        HStack {
                            if testingConnection {
                                ProgressView().scaleEffect(0.5).frame(width: 15, height: 15)
                            } else {
                                Image(systemName: "network")
                            }
                            Text("Test Connection")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .disabled(testingConnection)
                    
                    if let status = testStatus {
                        Text(status)
                            .font(.caption)
                            .foregroundColor(testSuccess ? .green : .red)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }

                Section(header: Text("General Preferences")) {
                    Picker("Language", selection: $preferredLanguage) {
                        ForEach(languages, id: \.self) {
                            Text($0)
                        }
                    }
                }
                
                Section(header: Text("Interview Context (Resume & Job Description)")) {
                    VStack(alignment: .leading) {
                        Text("Resume")
                            .font(.caption)
                            .foregroundColor(.gray)
                        ZStack(alignment: .topLeading) {
                            TextEditor(text: $userResume)
                                .frame(height: 100)
                                .font(.system(.body, design: .monospaced))
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.gray.opacity(0.2), lineWidth: 1))
                            if userResume.isEmpty {
                                Text("Paste your resume text here...")
                                    .foregroundColor(.gray.opacity(0.5))
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                                    .allowsHitTesting(false)
                            }
                        }
                        
                        Text("Job Description")
                            .font(.caption)
                            .foregroundColor(.gray)
                            .padding(.top, 8)
                        ZStack(alignment: .topLeading) {
                            TextEditor(text: $jobDescription)
                                .frame(height: 100)
                                .font(.system(.body, design: .monospaced))
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.gray.opacity(0.2), lineWidth: 1))
                            if jobDescription.isEmpty {
                                Text("Paste the target job description here...")
                                    .foregroundColor(.gray.opacity(0.5))
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                }
                
                Section(header: Text("App Transparency")) {
                    HStack {
                        Slider(value: $appTransparency, in: 0.1...1.0)
                        Text("\(Int(appTransparency * 100))%")
                            .frame(width: 40)
                    }
                }
                
                Section(header: Text("Model Persona")) {
                    TextEditor(text: $systemPrompt)
                        .frame(height: 100)
                        .font(.system(.body, design: .monospaced))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.gray.opacity(0.5), lineWidth: 1))
                    
                    Button("Reset to Default Persona") {
                        systemPrompt = InterviewPatterns.defaultSystemPrompt
                    }
                    .font(.caption)
                    .padding(.top, 4)
                }
            }
            .padding()
        }
        .frame(width: 450, height: 600)
    }
    
    private func testCurrentConnection() {
        testingConnection = true
        testStatus = "Verifying..."
        testSuccess = false
        
        if preferLocalModel {
            testOllama()
        } else {
            testGemini()
        }
    }
    
    private func testOllama() {
        guard let url = URL(string: "http://localhost:11434/api/tags") else {
            updateStatus("Invalid Ollama URL", success: false)
            return
        }
        
        let task = URLSession.shared.dataTask(with: url) { data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    updateStatus("Failed: \(error.localizedDescription)", success: false)
                    return
                }
                
                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let modelsResult = json["models"] as? [[String: Any]] else {
                    updateStatus("Failed: Ollama running but returned invalid response.", success: false)
                    return
                }
                
                let found = modelsResult.contains { ($0["name"] as? String)?.contains(localModelName) ?? false }
                if found {
                    updateStatus("Success! Model '\(localModelName)' is ready.", success: true)
                } else {
                    updateStatus("Warning: Ollama is running, but '\(localModelName)' not found in tags.", success: false)
                }
            }
        }
        task.resume()
    }
    
    private func testGemini() {
        if apiKey.isEmpty {
            updateStatus("Failed: API Key is missing.", success: false)
            return
        }
        
        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(selectedModel)?key=\(apiKey)")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    updateStatus("Failed: \(error.localizedDescription)", success: false)
                    return
                }
                
                if let httpResponse = response as? HTTPURLResponse {
                    if httpResponse.statusCode == 200 {
                        updateStatus("Success! Gemini API is responding correctly.", success: true)
                    } else if httpResponse.statusCode == 400 {
                        updateStatus("Failed: Invalid API Key or Model Name (400).", success: false)
                    } else {
                        updateStatus("Failed: Status Code \(httpResponse.statusCode)", success: false)
                    }
                }
            }
        }
        task.resume()
    }
    
    private func updateStatus(_ msg: String, success: Bool) {
        self.testStatus = msg
        self.testSuccess = success
        self.testingConnection = false
    }
}
