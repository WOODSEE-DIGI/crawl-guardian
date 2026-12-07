#!/usr/bin/env swift

import Foundation
import SwiftUI

/// Manages Playwright browser session for web crawling with anti-bot detection
class PlaywrightSession: ObservableObject {
    // MARK: - Published Properties
    
    @Published var isRunning = false
    @Published var currentUrl: String = ""
    @Published var statusMessage: String = "Idle"
    @Published var progressPercentage: Double = 0.0
    @Published var errorMessage: String? = nil
    
    // MARK: - Properties
    
    private(set) var playwrightSession: Any?
    private let baseURL: URL
    private let maxTimeout: TimeInterval = 30.0
    
    /// Session ID for tracking
    private(set) var sessionId: String {
        return UUID().uuidString
    }
    
    // MARK: - Initialization
    
    init(baseURL: URL? = nil) {
        self.baseURL = baseURL ?? URL(fileURLWithPath: "/")
    }
    
    deinit {
        Task { await cleanup() }
    }
    
    // MARK: - Session Management
    
    /// Start a new Playwright browser session
    func startSession() async throws {
        guard !isRunning else {
            throw CrawlerError.alreadyRunning("Session already active")
        }
        
        statusMessage = "Starting browser session..."
        isRunning = true
        
        do {
            // Initialize Playwright session here
            statusMessage = "Browser ready"
        } catch {
            errorMessage = "Failed to start session: \(error.localizedDescription)"
            throw error
        }
    }
    
    /// Stop and cleanup the browser session
    func stopSession() async {
        isRunning = false
        statusMessage = "Stopping session..."
        await cleanup()
    }
    
    private func cleanup() async {
        playwrightSession = nil
        currentUrl = ""
        statusMessage = "Idle"
    }
    
    // MARK: - Navigation Methods
    
    /// Navigate to a URL and wait for content to load
    func navigate(to urlString: String) async throws -> Bool {
        guard isRunning else {
            throw CrawlerError.noSession("No active browser session")
        }
        
        statusMessage = "Navigating to \(urlString)..."
        currentUrl = urlString
        return true
    }
    
    /// Navigate to URL with extended wait time for JavaScript-heavy pages
    func navigateWithWait(to urlString: String, timeout: TimeInterval = 10.0) async throws {
        try await navigate(to: urlString)
        try await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
    }
    
    // MARK: - State Capture
    
    /// Capture current browser state (cookies, localStorage, DOM snapshot)
    func captureState() async throws -> SessionState {
        guard isRunning else {
            throw CrawlerError.noSession("Cannot capture state without active session")
        }
        
        statusMessage = "Capturing browser state..."
        
        // Placeholder for actual Playwright implementation
        let cookies: [Cookie] = []
        var localStorage: [String: String] = [:]
        
        let state = SessionState(
            capturedAt: Date(),
            url: currentUrl,
            cookies: cookies,
            localStorage: localStorage,
            domSnapshot: nil
        )
        
        statusMessage = "State captured at \(currentUrl)"
        return state
    }
    
    /// Save browser state to file system
    func saveState(_ state: SessionState, to path: URL? = nil) throws {
        let targetPath = path ?? URL(fileURLWithPath: "/tmp/spi_crawler_state_\(sessionId).json")
        try state.save(to: targetPath)
        statusMessage = "State saved to \(targetPath.path)"
    }
    
    /// Restore browser state from file
    func restoreState(from path: URL) async throws {
        guard isRunning else {
            throw CrawlerError.noSession("Cannot restore without active session")
        }
        
        statusMessage = "Restoring state from \(path.path)..."
        let state = try SessionState.load(from: path)
        
        // Restore cookies and localStorage here
        if state.url != currentUrl {
            try await navigate(to: state.url)
        }
        
        statusMessage = "State restored successfully"
    }
    
    // MARK: - DOM Interaction Methods
    
    /// Get page title
    func getTitle() async throws -> String? {
        return currentUrl.components(separatedBy: "/").last
    }
    
    /// Get current URL
    func getCurrentUrl() -> String? {
        return currentUrl
    }
    
    /// Take screenshot of current page (placeholder)
    func takeScreenshot(path: URL) async throws {
        statusMessage = "Taking screenshot..."
    }
    
    /// Get page content as HTML (placeholder)
    func getHtml() async throws -> String? {
        return nil
    }
    
    // MARK: - Element Interaction Methods
    
    /// Click an element by selector
    func click(selector: String) async throws {
        statusMessage = "Clicking element: \(selector)..."
    }
    
    /// Type text into an input field
    func typeText(selector: String, text: String) async throws {
        statusMessage = "Typing in element: \(selector)..."
    }
    
    /// Wait for element to appear
    func waitForElement(_ selector: String) async throws {
        statusMessage = "Waiting for element: \(selector)..."
        try await Task.sleep(nanoseconds: 1_000_000_000) // Simulate wait
    }
    
    // MARK: - Anti-Bot Detection
    
    /// Check if page shows bot protection indicators
    func detectBotProtection() async throws -> (isProtected: Bool, reasons: [String]) {
        var reasons: [String] = []
        let protectedPatterns = [
            (pattern: "just a moment", name: "Cloudflare Challenge"),
            (pattern: "checking your browser", name: "Cloudflare Browser Check"),
            (pattern: "recaptcha", name: "reCAPTCHA"),
            (pattern: "hcaptcha", name: "hCaptcha"),
            (pattern: "access denied", name: "Access Denied Page")
        ]
        
        for patternInfo in protectedPatterns {
            if currentUrl.lowercased().contains(patternInfo.pattern) {
                reasons.append(patternInfo.name)
            }
        }
        
        return (reasons.isEmpty ? false : true, reasons)
    }
}

// MARK: - Error Types

enum CrawlerError: LocalizedError {
    case alreadyRunning(String)
    case noSession(String)
    case elementNotFound(String)
    case navigationFailed(String)
    case stateCaptureFailed(String)
    
    var errorDescription: String? {
        switch self {
        case .alreadyRunning(let msg):
            return "Crawler already running: \(msg)"
        case .noSession(let msg):
            return "No active session: \(msg)"
        case .elementNotFound(let selector):
            return "Element not found: \(selector)"
        case .navigationFailed(let msg):
            return "Navigation failed: \(msg)"
        case .stateCaptureFailed(let msg):
            return "State capture failed: \(msg)"
        }
    }
}
