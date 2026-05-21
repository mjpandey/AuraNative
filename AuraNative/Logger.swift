import Foundation

class AppLogger {
    static let shared = AppLogger()
    let logFileURL: URL
    
    private init() {
        // We will store the log file in the Documents directory so it's easy to find.
        let paths = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
        let documentsDirectory = paths[0]
        self.logFileURL = documentsDirectory.appendingPathComponent("AuraApp_Debug.log")
        
        log("-----------------------------------------")
        log("Aura App Initialized")
        log("Log file path: \(self.logFileURL.path)")
    }
    
    func log(_ message: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        let dateString = formatter.string(from: Date())
        let text = "[\(dateString)] \(message)\n"
        
        // Also print to standard console for debugging compiled versions
        print(text, terminator: "")
        
        if let data = text.data(using: .utf8) {
            if FileManager.default.fileExists(atPath: logFileURL.path) {
                if let fileHandle = try? FileHandle(forWritingTo: logFileURL) {
                    fileHandle.seekToEndOfFile()
                    fileHandle.write(data)
                    fileHandle.closeFile()
                } else {
                    print("Failed to open FileHandle for writing")
                }
            } else {
                try? data.write(to: logFileURL, options: .atomic)
            }
        }
    }
    
    func logCrash(_ message: String) {
        log("CRITICAL ERROR: " + message)
    }
}
