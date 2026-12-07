import Foundation

/// Captures and restores session state for resuming after anti-bot pause
struct SessionState: Codable, Equatable {
    let timestamp: Date
    let url: String
    var cookies: [Cookie]
    var localStorageData: [String: String]
    var headers: [String: String]
    
    init(url: String, cookies: [Cookie], localStorageData: [String: String], headers: [String: String]) {
        self.timestamp = Date()
        self.url = url
        self.cookies = cookies
        self.localStorageData = localStorageData
        self.headers = headers
    }
    
    var dumpDescription: String {
        """
        === SESSION STATE DUMP ===
        URL: \(url)
        Timestamp: \(timestamp, format: ISO8601FormatStyle())
        
        Cookies (\(cookies.count)):
        \(cookies.map { "\(-\t)\(\($0.name): \($0.value.prefix(20))..." }).joined(separator: "\n"))
        
        LocalStorage Items (\(localStorageData.count)):
        \(Array(localStorageData.prefix(10)).map { "\(-\t)\($0.key) = \($0.value.prefix(50)...)" }.joined(separator: "\n"))
        
        Headers (\(headers.count)):
        \(Array(headers.prefix(10)).map { "\(-\t)\($0.key): \($0.value.prefix(30))..." }.joined(separator: "\n"))
        === END STATE DUMP ===
        """
    }
    
    struct Cookie: Codable, Equatable {
        let name: String
        let value: String
        var domain: String?
        var path: String?
        var expires: Date?
        
        init(name: String, value: String) {
            self.name = name
            self.value = value
        }
    }
}

/// Manages session state for pause/resume functionality
class SessionStateManager {
    static let shared = SessionStateManager()
    
    private var currentState: SessionState?
    private let fileManager = FileManager.default
    
    /// Save current session state to disk
    func save(_ state: SessionState, in directory: URL = defaultDirectory) -> Result<URL, Error> {
        do {
            try self.createDirectories(in: directory)
            
            // Create filename with timestamp for uniqueness
            let fileName = "session_\(state.timestamp.description.components(separatedBy: " ").first ?? "unknown").json"
            let filePath = directory.appendingPathComponent(fileName)
            
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(state)
            
            try data.write(to: filePath)
            currentState = state
            
            return .success(filePath)
        } catch {
            return .failure(error)
        }
    }
    
    /// Load the most recent saved session state
    func loadMostRecent(in directory: URL = defaultDirectory) -> SessionState? {
        guard let files = try? directory.contents(), !files.isEmpty else { return nil }
        
        // Sort by modification date (most recent first)
        let sortedFiles = files.sorted { $0.modificationDate ?? Date.distantPast > ($1.modificationDate ?? Date.distantPast) }
        
        guard let latestFile = sortedFiles.first,
              let data = try? Data(contentsOf: latestFile),
              let state = try? JSONDecoder().decode(SessionState.self, from: data) else {
            return nil
        }
        
        currentState = state
        return state
    }
    
    /// Get current state (in-memory or loaded)
    var currentState: SessionState? {
        if self.currentState == nil {
            _ = loadMostRecent()
        }
        return self.currentState
    }
    
    private let defaultDirectory: URL = {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let appSupport = documents.appendingPathComponent("HumanLoopCrawler")
        try? FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
        return appSupport
    }()
    
    private func createDirectories(in directory: URL) throws {
        if !fileManager.fileExists(atPath: directory.path) {
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [FileAttributeKey.posixPermissions: 0o755]
            )
        }
    }
}

// MARK: - Browser Integration (Playwright-style)
/// Extension for capturing state from browser automation
extension SessionState {
    /// Create session state from browser cookies and localStorage
    static func captureFromBrowser(
        cookies: [[String: String]],  // From browser.cookies() or equivalent
        localStorage: [String: Any],   // From page.evaluate("() => Object.entries(localStorage)")
        currentUrl: String,
        headers: [String: String] = [:]
    ) -> SessionState {
        
        let cookies = cookies.compactMap { dict -> Cookie? in
            guard let name = dict["name"],
                  let value = dict["value"] else { return nil }
            
            return Cookie(
                name: name,
                value: value,
                domain: dict["domain"],
                path: dict["path"],
                expires: dict["expires"].flatMap { Date(timeIntervalSince1970: $0) }
            )
        }
        
        let localStorageData = Dictionary(uniqueKeysWithValues: 
            (localStorage as? [String: Any])?.map { ($0.key, String(describing: $0.value)) } ?? [])
        
        return SessionState(
            url: currentUrl,
            cookies: cookies,
            localStorageData: localStorageData,
            headers: headers
        )
    }
}

#if DEBUG
extension SessionStateManager {
    static func demo() {
        let sampleCookies = [
            Cookie(name: "session_id", value: "abc123xyz"),
            Cookie(name: "_cfuvid", value: "long_token_value_here")
        ]
        
        let state = SessionState(
            url: "https://swiftpackageindex.com",
            cookies: sampleCookies,
            localStorageData: ["user_pref": "dark_mode", "visited_pages": "5"],
            headers: ["User-Agent": "Mozilla/5.0..."]
        )
        
        print(state.dumpDescription)
    }
}
#endif
