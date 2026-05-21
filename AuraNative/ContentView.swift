import SwiftUI
import AppKit

struct ContentView: View {
    @StateObject private var analyzer = ScreenAnalyzer()
    @StateObject private var audioTranscriber = AudioTranscriber()
    @AppStorage("apiKey") private var apiKey: String = ""
    @AppStorage("systemPrompt") private var systemPrompt: String = InterviewPatterns.defaultSystemPrompt
    @AppStorage("preferredLanguage") private var preferredLanguage: String = "Java"
    @AppStorage("appTransparency") private var appTransparency: Double = 0.9
    @AppStorage("selectedModel") private var selectedModel: String = "gemini-3-flash-preview"
    @AppStorage("userResume") private var userResume: String = ""
    @AppStorage("jobDescription") private var jobDescription: String = ""
    @AppStorage("preferLocalModel") private var preferLocalModel: Bool = false
    @AppStorage("localModelName") private var localModelName: String = "deepseek-coder:1.3b"
    
    @State private var isDragging: Bool = false
    @State private var dragOffset: CGSize = .zero
    @State private var followUpText: String = ""
    
    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack {
                    Image(systemName: "sparkles")
                        .foregroundColor(.purple)
                    Text("Aura")
                        .font(.headline)
                        .fontWeight(.bold)
                    
                    Spacer()
                    
                    // Explicit Drag Handle in the middle
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.gray.opacity(0.5))
                        .padding(.horizontal, 20)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    if !isDragging { isDragging = true }
                                    if let window = NSApp.keyWindow {
                                        let newOrigin = CGPoint(
                                            x: window.frame.origin.x + value.translation.width,
                                            y: window.frame.origin.y - value.translation.height
                                        )
                                        window.setFrameOrigin(newOrigin)
                                    }
                                }
                                .onEnded { _ in isDragging = false }
                        )

                    Spacer()
                    
                    Button(action: {
                        AppLogger.shared.log("Gear icon clicked - sending ShowSettings notification")
                        NotificationCenter.default.post(name: NSNotification.Name("ShowSettings"), object: nil)
                    }) {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 16))
                            .foregroundColor(.gray)
                    }
                    .buttonStyle(PlainButtonStyle())
                    
                    Button(action: { NSApp.terminate(nil) }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(.gray)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
                .frame(height: 30)
                
                HStack(spacing: 12) {
                    Text("Opacity")
                        .font(.caption)
                        .foregroundColor(.gray)
                    Slider(value: $appTransparency, in: 0.1...1.0)
                        .accentColor(.purple)
                        .controlSize(.small)
                    Text("\(Int(appTransparency * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.gray)
                        .frame(width: 40, alignment: .trailing)
                }
                .padding(.top, 4)
            }
            .padding()
            .background(Color.black.opacity(0.3))
            
            // Content
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    
                    // Audio Transcript Section (if active)
                    if audioTranscriber.isListening || !audioTranscriber.currentTranscript.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: "mic.fill")
                                    .foregroundColor(audioTranscriber.isListening ? .green : .gray)
                                Text("Live Transcript")
                                    .font(.caption)
                                    .fontWeight(.bold)
                                    .foregroundColor(.gray)
                            }
                            
                            Text(audioTranscriber.currentTranscript.isEmpty ? "Listening..." : audioTranscriber.currentTranscript)
                                .font(.system(size: 13, design: .serif))
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.black.opacity(0.3))
                                .cornerRadius(8)
                            
                            if !audioTranscriber.aiHint.isEmpty || audioTranscriber.isProcessingHint {
                                HStack {
                                    Image(systemName: "bolt.fill")
                                        .foregroundColor(.accentColor)
                                    Text("Audio Hint")
                                        .font(.caption)
                                        .fontWeight(.bold)
                                        .foregroundColor(.accentColor)
                                    if audioTranscriber.isProcessingHint {
                                        ProgressView().scaleEffect(0.5)
                                    }
                                }
                                .padding(.top, 4)
                                
                                if !audioTranscriber.aiHint.isEmpty {
                                    Text(audioTranscriber.aiHint)
                                        .font(.system(.body, design: .default))
                                        .padding(10)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(Color.blue.opacity(0.2))
                                        .cornerRadius(8)
                                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.blue.opacity(0.3), lineWidth: 1))
                                }
                            }
                        }
                        .padding(.bottom, 8)
                        
                        Divider().background(Color.gray.opacity(0.5))
                    }
                    
                    // Screen Analysis Section
                    if analyzer.isAnalyzing {
                        HStack {
                            ProgressView()
                                .scaleEffect(0.8)
                            Text("Analyzing screen...")
                                .foregroundColor(.gray)
                        }
                        .padding()
                    } else if analyzer.solution.isEmpty {
                        VStack(spacing: 16) {
                            Image(systemName: "viewfinder")
                                .font(.system(size: 40))
                                .foregroundColor(.purple.opacity(0.5))
                            Text("Ready to analyze.\nClick the button below when a DSA question is visible on screen.")
                                .multilineTextAlignment(.center)
                                .foregroundColor(.gray)
                                .font(.subheadline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                    } else {
                        VStack {
                            Text(analyzer.solution)
                                .font(.system(.body, design: .monospaced))
                                .padding()
                                .background(Color.black.opacity(0.2))
                                .cornerRadius(8)
                                .textSelection(.enabled)
                            
                                HStack(spacing: 8) {
                                    TextField("Follow-up question...", text: $followUpText)
                                        .textFieldStyle(PlainTextFieldStyle())
                                        .padding(8)
                                        .background(Color.black.opacity(0.3))
                                        .cornerRadius(8)
                                        .onSubmit {
                                            if !followUpText.isEmpty {
                                                analyzer.sendFollowup(question: followUpText, apiKey: apiKey, modelName: selectedModel, preferLocal: preferLocalModel, localModel: localModelName)
                                                followUpText = ""
                                            }
                                        }
                                    
                                    Button(action: {
                                        if audioTranscriber.isListening && audioTranscriber.isDictationOnly {
                                            audioTranscriber.stopListening()
                                        } else {
                                            // Stop main interview recording if it's on
                                            if audioTranscriber.isListening { audioTranscriber.stopListening() }
                                            
                                            // Start in dictation-only mode after ensuring auth
                                            audioTranscriber.requestAuthorization { authorized in
                                                if authorized {
                                                    audioTranscriber.startListening(
                                                        apiKey: apiKey, 
                                                        systemPrompt: systemPrompt, 
                                                        modelName: selectedModel, 
                                                        resume: userResume, 
                                                        jobDescription: jobDescription, 
                                                        preferLocal: preferLocalModel,
                                                        localModel: localModelName,
                                                        dictationOnly: true
                                                    )
                                                }
                                            }
                                        }
                                    }) {
                                        Image(systemName: (audioTranscriber.isListening && audioTranscriber.isDictationOnly) ? "mic.circle.fill" : "mic.circle")
                                            .font(.system(size: 20))
                                            .foregroundColor((audioTranscriber.isListening && audioTranscriber.isDictationOnly) ? .red : .purple)
                                    }
                                    .buttonStyle(PlainButtonStyle())
                                    
                                    Button(action: {
                                        if !followUpText.isEmpty {
                                            analyzer.sendFollowup(question: followUpText, apiKey: apiKey, modelName: selectedModel, preferLocal: preferLocalModel, localModel: localModelName)
                                            followUpText = ""
                                        }
                                    }) {
                                        Image(systemName: "arrow.right.circle.fill")
                                            .font(.system(size: 20))
                                            .foregroundColor(.purple)
                                    }
                                    .buttonStyle(PlainButtonStyle())
                                    .disabled(followUpText.isEmpty || analyzer.isAnalyzing)
                                }
                                .padding(.top, 8)
                                .onChange(of: audioTranscriber.currentTranscript) { newValue in
                                    if audioTranscriber.isDictationOnly && audioTranscriber.isListening {
                                        followUpText = newValue
                                    }
                                }
                        }
                    }
                }
                .padding()
            }
            
            // Footer Actions
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Button(action: {
                        if apiKey.isEmpty {
                            if let appDelegate = NSApp.delegate as? AppDelegate {
                                appDelegate.showSettingsWindow()
                            }
                        } else {
                            if audioTranscriber.isListening {
                                audioTranscriber.stopListening()
                            } else {
                                audioTranscriber.requestAuthorization { authorized in
                                    if authorized {
                                        audioTranscriber.startListening(
                                            apiKey: apiKey, 
                                            systemPrompt: systemPrompt, 
                                            modelName: selectedModel, 
                                            resume: userResume, 
                                            jobDescription: jobDescription, 
                                            preferLocal: preferLocalModel,
                                            localModel: localModelName
                                        )
                                    }
                                }
                            }
                        }
                    }) {
                        VStack {
                            Image(systemName: audioTranscriber.isListening ? "mic.slash.fill" : "mic.fill")
                                .font(.system(size: 18))
                        }
                        .frame(width: 50, height: 50)
                        .background(audioTranscriber.isListening ? Color.red.opacity(0.8) : Color.black.opacity(0.5))
                        .cornerRadius(12)
                        .foregroundColor(.white)
                    }
                    .buttonStyle(PlainButtonStyle())
                    
                    if audioTranscriber.isListening {
                        Button(action: {
                            audioTranscriber.forceProcess(
                                apiKey: apiKey, 
                                systemPrompt: systemPrompt, 
                                modelName: selectedModel, 
                                resume: userResume, 
                                jobDescription: jobDescription, 
                                preferLocal: preferLocalModel,
                                localModel: localModelName
                            )
                        }) {
                            Image(systemName: "paperplane.fill")
                                .font(.system(size: 14))
                                .frame(width: 30, height: 50)
                                .background(Color.green.opacity(0.8))
                                .cornerRadius(12)
                                .foregroundColor(.white)
                        }
                        .buttonStyle(PlainButtonStyle())
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                
                HStack(spacing: 12) {
                    // DSA Button
                    Button(action: {
                        if apiKey.isEmpty && !preferLocalModel {
                            if let appDelegate = NSApp.delegate as? AppDelegate { appDelegate.showSettingsWindow() }
                        } else {
                            analyzer.analyzeScreen(
                                apiKey: apiKey,
                                mode: .dsa,
                                language: preferredLanguage,
                                modelName: selectedModel,
                                resume: userResume,
                                jd: jobDescription,
                                preferLocal: preferLocalModel,
                                localModel: localModelName
                            )
                        }
                    }) {
                        VStack(spacing: 4) {
                            Image(systemName: "cpu")
                                .font(.system(size: 16, weight: .bold))
                            Text("DSA Solution")
                                .font(.system(size: 12, weight: .bold))
                        }
                        .frame(maxWidth: .infinity, maxHeight: 50)
                        .background(Color.blue.opacity(0.8))
                        .cornerRadius(12)
                        .foregroundColor(.white)
                    }
                    .buttonStyle(PlainButtonStyle())
                    .disabled(analyzer.isAnalyzing)

                    // Analyst Button
                    Button(action: {
                        if apiKey.isEmpty && !preferLocalModel {
                            if let appDelegate = NSApp.delegate as? AppDelegate { appDelegate.showSettingsWindow() }
                        } else {
                            analyzer.analyzeScreen(
                                apiKey: apiKey,
                                mode: .analyst,
                                language: preferredLanguage,
                                modelName: selectedModel,
                                resume: userResume,
                                jd: jobDescription,
                                preferLocal: preferLocalModel,
                                localModel: localModelName
                            )
                        }
                    }) {
                        VStack(spacing: 4) {
                            Image(systemName: "brain.head.profile")
                                .font(.system(size: 16, weight: .bold))
                            Text("AI Analyst")
                                .font(.system(size: 12, weight: .bold))
                        }
                        .frame(maxWidth: .infinity, maxHeight: 50)
                        .background(LinearGradient(gradient: Gradient(colors: [Color.purple, Color.blue]), startPoint: .leading, endPoint: .trailing))
                        .cornerRadius(12)
                        .foregroundColor(.white)
                    }
                    .buttonStyle(PlainButtonStyle())
                    .disabled(analyzer.isAnalyzing)
                }
            }
            .padding()
        }
        .frame(minWidth: 440, maxWidth: .infinity, minHeight: 500, maxHeight: .infinity)
        .background(VisualEffectView(material: .hudWindow, blendingMode: .behindWindow))
        .cornerRadius(16)
        .opacity(analyzer.isHidingForCapture ? 0 : appTransparency)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.white.opacity(0.1), lineWidth: 1)
        )
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("TriggerAnalysis"))) { _ in
            if (preferLocalModel || !apiKey.isEmpty) && !analyzer.isAnalyzing {
                analyzer.analyzeScreen(
                    apiKey: apiKey, 
                    mode: .analyst, 
                    language: preferredLanguage, 
                    modelName: selectedModel, 
                    resume: userResume, 
                    jd: jobDescription, 
                    preferLocal: preferLocalModel,
                    localModel: localModelName
                )
            }
        }
    }
}

// Visual Effect for Glassmorphism
struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}
