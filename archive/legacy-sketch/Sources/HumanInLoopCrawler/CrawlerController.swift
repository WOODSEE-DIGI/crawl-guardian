import Foundation

/// Main controller that coordinates crawling with pause/resume capability
class CrawlerController: ObservableObject {
    enum State {
        case idle
        case running(URL)
        case paused(PauseSignal, SessionState)
        case error(Error)
        case completed(Set<String>)
    }
    
    @Published var state: State = .idle
    
    private let detector = AntiBotDetector()
    private let sessionManager = SessionStateManager.shared
    private var visitedURLs = Set<String>()
    
    init() {}
    
    /// Start crawling a URL
    func startCrawling(url: String) {
        guard !visitedURLs.contains(url) else { return }
        
        state = .running(URL(string: url)!)
        Task { await crawl(url: url) }
    }
    
    private func crawl(url: String) async {
        visitedURLs.insert(url)
        
        do {
            let (html, statusCode, headers) = try await fetchPage(url: url)
            
            // Check for anti-bot protection
            let detection = detector.detect(from: html, statusCode: statusCode, headers: headers)
            
            if detection.isProtected && detection.confidence > 0.6 {
                await handleProtection(detected: detection)
                return
            }
            
            // Process successful response (extract links, content, etc.)
            let links = extractLinks(from: html, baseUrl: url)
            state = .running(URL(string: links.first ?? url)!)
            
            // Continue crawling discovered links
            for link in links {
                if !visitedURLs.contains(link) && isAllowed(link) {
                    await crawl(url: link)
                }
            }
            
        } catch {
            state = .error(error)
        }
    }
    
    private func handleProtection(detected: AntiBotDetector.DetectionResult) async {
        let signal = AntiBotDetector.createPauseSignal(for: detected)
        
        // Capture current session state before pausing
        let sessionState = SessionState(
            url: String(describing: state),
            cookies: [],  // Would be captured from browser
            localStorageData: [:],
            headers: [:]  // Current request headers
        )
        
        await MainActor.run {
            self.state = .paused(signal, sessionState)
        }
        
        print("=== PAUSED ===")
        print(signal.debugInfo)
    }
    
    private func fetchPage(url: String) async throws -> (html: String, statusCode: Int, headers: [String: String]) {
        // Placeholder - integrate with URLSession or Playwright here
        // This would return the actual HTTP response
        
        throw NSError(domain: "CrawlerController", code: 0, userInfo: [NSLocalizedDescriptionKey: "Network fetch not implemented yet"])
    }
    
    private func extractLinks(from html: String, baseUrl: String) -> Set<String> {
        // Simple link extraction - would use HTMLParser or similar for robust parsing
        let links = Set<String>(html.components(separatedBy: #"href="[^"]*"#).dropFirst().compactMap { part in
            guard let range = part.range(of: "\"") else { return nil }
            return String(part[..<range.lowerBound])
        }.map { "\($0)\(baseUrl)" })
        
        return links.filter { URL(string: $0) != nil }
    }
    
    private func isAllowed(_ url: String) -> Bool {
        // Implement crawl rules (robots.txt, same domain only, etc.)
        true
    }
}

// MARK: - Resume from pause
extension CrawlerController {
    /// Resume crawling after human resolves the anti-bot challenge
    func resumeAfterHumanResolution() async {
        guard case .paused(_, let sessionState) = state else { return }
        
        // Restore session (cookies, localStorage, etc.) here
        
        // Continue from saved URL or retry with restored state
        print("Resuming crawl with restored session...")
        await crawl(url: sessionState.url)
    }
}

// MARK: - State management
extension CrawlerController {
    var currentURL: String? {
        switch state {
            case .running(let url): return url.absoluteString
            default: return nil
        }
    }
    
    var isPaused: Bool {
        if case .paused = state { return true }
        return false
    }
}

// MARK: - ObservableObject conformance for SwiftUI
extension CrawlerController {}
