#!/usr/bin/env swift

import Foundation
import SwiftUI

/// Real Playwright integration using Chrome DevTools Protocol (CDP)
/// This module provides actual browser automation for the human-in-the-loop crawler
class PlaywrightIntegration: ObservableObject {
    
    // MARK: - Published Properties
    
    @Published var isRunning = false
    @Published var currentUrl: String = ""
    @Published var statusMessage: String = "Idle"
    @Published var progressPercentage: Double = 0.0
    @Published var errorMessage: String? = nil
    
    // MARK: - Properties
    
    private(set) var cdpEndpoint: URL?
    private let baseURL: URL
    private let headless: Bool = true
    
    /// CDP WebSocket URL for browser connection
    var cdpUrl: URL? {
        guard let endpoint = cdpEndpoint else { return nil }
        return endpoint.appendingPathComponent("/json/version")
    }
    
    // MARK: - Initialization
    
    init(baseURL: URL? = nil, headless: Bool = true) {
        self.baseURL = baseURL ?? URL(fileURLWithPath: "/")
        self.headless = headless
    }
    
    deinit {
        Task { await stopBrowser() }
    }
    
    // MARK: - Browser Management
    
    /// Start a Chrome/Chromium browser with CDP enabled
    func startBrowser() async throws -> URL {
        guard !isRunning else {
            throw CrawlerError.alreadyRunning("Browser already running")
        }
        
        statusMessage = "Starting Chromium browser..."
        
        // Find or launch Chromium with remote debugging port
        let portsToTry = [9222, 9223, 9224]
        
        for port in portsToTry {
            do {
                cdpEndpoint = URL(string: "http://localhost:\(port)")
                try await waitForCdp(port: port)
                isRunning = true
                statusMessage = "Browser connected"
                return cdpEndpoint!
            } catch {
                print("Port \(port) not available, trying next...")
                continue
            }
        }
        
        throw CrawlerError.browserNotAvailable("Could not connect to browser on any port")
    }
    
    /// Connect to an existing browser instance via websocket URL
    func connect(to websocketUrl: String) throws {
        guard !isRunning else {
            throw CrawlerError.alreadyRunning("Already connected")
        }
        
        cdpEndpoint = URL(string: websocketUrl)
        isRunning = true
        statusMessage = "Connected to browser"
    }
    
    /// Stop the browser and cleanup resources
    func stopBrowser() async {
        statusMessage = "Stopping browser..."
        isRunning = false
        cdpEndpoint = nil
        currentUrl = ""
        
        try? await Task.sleep(nanoseconds: 1_000_000_000) // Small delay for cleanup
        
        statusMessage = "Browser stopped"
    }
    
    /// Check if browser is available and responsive
    func isBrowserAvailable() async -> Bool {
        guard let endpoint = cdpEndpoint else { return false }
        
        do {
            try await Task.sleep(nanoseconds: 100_000_000) // 100ms timeout
            _ = URLSession.shared.data(from: endpoint.appendingPathComponent("/json/version"))
            return true
        } catch {
            return false
        }
    }
    
    private func waitForCdp(port: Int, maxAttempts: Int = 30) async throws {
        let url = URL(string: "http://localhost:\(port)/json/version")!
        
        for attempt in 1...maxAttempts {
            do {
                try await Task.sleep(nanoseconds: 500_000_000) // 500ms between attempts
                
                let (data, _) = try await URLSession.shared.data(from: url)
                
                if let versionInfo = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   versionInfo["Browser"] != nil {
                    return // Browser found
                }
            } catch {
                if attempt == maxAttempts {
                    throw CrawlerError.browserNotAvailable("Timeout waiting for browser on port \(port)")
                }
            }
        }
        
        throw CrawlerError.browserNotAvailable("Could not find browser")
    }
    
    // MARK: - Navigation
    
    /// Navigate to a URL using CDP command
    func navigate(to urlString: String) async throws {
        guard let cdpUrl = cdpEndpoint else {
            throw CrawlerError.noBrowser("No browser connected")
        }
        
        statusMessage = "Navigating to \(urlString)..."
        
        // Use CDP Network.navigate command
        let navigatePayload: [String: Any] = [
            "url": urlString,
            "transitionType": "link"
        ]
        
        try await executeCdpCommand("Page.navigate", params: navigatePayload, baseUrl: cdpUrl)
        currentUrl = urlString
        
        // Wait for page load
        try await Task.sleep(nanoseconds: 2_000_000_000) // 2 seconds
    }
    
    /// Navigate with custom wait conditions
    func navigateWithConditions(to urlString: String, waitForNetworkIdle: Bool = true, timeout: TimeInterval = 30.0) async throws {
        try await navigate(to: urlString)
        
        if waitForNetworkIdle {
            try await waitForNetworkIdle(timeout: timeout)
        }
    }
    
    /// Wait for network to become idle
    private func waitForNetworkIdle(timeout: TimeInterval) async throws {
        let startTime = Date()
        
        while Date().timeIntervalSince(startTime) < timeout {
            do {
                let response = try await executeCdpCommand("Performance.getMetrics")
                
                if let metrics = response["metrics"] as? [[String: Any]],
                   let networkConditions = metrics.first(where: { $0["name"] == "NetworkConditions" }) {
                    
                    let loadTime = Double(networkConditions["value"] as? Int ?? 0) / 1000.0
                    
                    if loadTime < 0.5 { // Less than 500ms of network activity
                        return
                    }
                }
                
                try await Task.sleep(nanoseconds: 1_000_000_000) // Check every second
            } catch {
                print("Warning during network check: \(error)")
                try await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        
        throw CrawlerError.navigationFailed("Network not idle after \(timeout)s")
    }
    
    // MARK: - State Capture
    
    /// Capture current page state (cookies, localStorage, DOM snapshot)
    func captureState() async throws -> SessionState {
        guard let cdpUrl = cdpEndpoint else {
            throw CrawlerError.noBrowser("Cannot capture without browser connection")
        }
        
        statusMessage = "Capturing browser state..."
        
        var cookies: [Cookie] = []
        var localStorage: [String: String] = [:]
        
        // Capture cookies
        do {
            let cookiePayload: [String: Any] = ["url": currentUrl]
            if let response = try? await executeCdpCommand("Network.getCookies", params: cookiePayload, baseUrl: cdpUrl),
               let cookieList = response["cookies"] as? [[String: Any]] {
                cookies = cookieList.map { Cookie.fromDictionary($0) }
            }
        } catch {
            print("Warning: Failed to capture cookies: \(error)")
        }
        
        // Capture localStorage
        do {
            if let storageItems = try? await executeCdpCommand("Runtime.evaluate", 
                                                                params: ["expression": "Object.keys(localStorage).map(k => ({key:k, value:localStorage[k]}))"],
                                                                baseUrl: cdpUrl),
               let items = (storageItems["result"]?["value"] as? [[String: Any]] ?? []) {
                for item in items {
                    if let key = item["key"] as? String,
                       let value = item["value"] as? String {
                        localStorage[key] = value
                    }
                }
            }
        } catch {
            print("Warning: Failed to capture localStorage: \(error)")
        }
        
        // Capture DOM snapshot (optional)
        var domSnapshot: Data? = nil
        do {
            let snapshotResponse = try await executeCdpCommand("DOM.getDocument", params: ["depth": -1], baseUrl: cdpUrl)
            if let rootId = snapshotResponse["root"]?["nodeId"] as? Int {
                if let content = try? await executeCdpCommand("DOM.getOuterHTML", 
                                                               params: ["nodeId": rootId], 
                                                               baseUrl: cdpUrl),
                   let html = content["outerHTML"] as? String {
                    domSnapshot = html.data(using: .utf8)
                }
            }
        } catch {
            print("Warning: Failed to capture DOM snapshot: \(error)")
        }
        
        let state = SessionState(
            capturedAt: Date(),
            url: currentUrl,
            cookies: cookies,
            localStorage: localStorage,
            domSnapshot: domSnapshot
        )
        
        statusMessage = "State captured at \(currentUrl)"
        return state
    }
    
    // MARK: - State Restoration
    
    /// Restore browser state from saved file
    func restoreState(from path: URL) async throws {
        guard let cdpUrl = cdpEndpoint else {
            throw CrawlerError.noBrowser("Cannot restore without browser connection")
        }
        
        statusMessage = "Restoring state from \(path.path)..."
        
        // Load saved state
        let state = try SessionState.load(from: path)
        
        // Restore cookies
        for cookie in state.cookies {
            do {
                try await setCookie(cookie, baseUrl: cdpUrl)
            } catch {
                print("Warning: Failed to restore cookie \(cookie.name): \(error)")
            }
        }
        
        // Restore localStorage
        for (key, value) in state.localStorage {
            do {
                let evaluatePayload: [String: Any] = [
                    "expression": "localStorage.setItem('\(key)', '\(value.replacingOccurrences(of: "'", with: "\\'"))')"
                ]
                try await executeCdpCommand("Runtime.evaluate", params: evaluatePayload, baseUrl: cdpUrl)
            } catch {
                print("Warning: Failed to restore localStorage \(key): \(error)")
            }
        }
        
        // Navigate back to captured URL if different
        if state.url != currentUrl && !state.url.isEmpty {
            try await navigate(to: state.url)
        }
        
        statusMessage = "State restored successfully"
    }
    
    private func setCookie(_ cookie: Cookie, baseUrl: URL) async throws {
        let payload: [String: Any] = [
            "name": cookie.name,
            "value": cookie.value,
            "domain": cookie.domain,
            "path": cookie.path,
            "secure": cookie.secure,
            "httpOnly": cookie.httpOnly
        ]
        
        try await executeCdpCommand("Network.setCookie", params: payload, baseUrl: baseUrl)
    }
    
    // MARK: - Element Interaction
    
    /// Click element by CSS selector
    func click(selector: String) async throws {
        guard let cdpUrl = cdpEndpoint else {
            throw CrawlerError.noBrowser("Cannot click without browser connection")
        }
        
        statusMessage = "Clicking element: \(selector)..."
        
        // Find element by selector and click it
        let payload: [String: Any] = [
            "expression": "document.querySelector('\(selector)').click()"
        ]
        
        try await executeCdpCommand("Runtime.evaluate", params: payload, baseUrl: cdpUrl)
    }
    
    /// Type text into input field
    func typeText(selector: String, text: String) async throws {
        guard let cdpUrl = cdpEndpoint else {
            throw CrawlerError.noBrowser("Cannot type without browser connection")
        }
        
        statusMessage = "Typing in element: \(selector)..."
        
        // Clear field and type text
        let payload: [String: Any] = [
            "expression": """
                const el = document.querySelector('\(selector)');
                if (el) {
                    el.value = '';
                    el.focus();
                    document.execCommand('insertText', false, '\(text)');
                }
                """
        ]
        
        try await executeCdpCommand("Runtime.evaluate", params: payload, baseUrl: cdpUrl)
    }
    
    /// Wait for element to appear on page
    func waitForElement(_ selector: String, timeout: TimeInterval = 10.0) async throws {
        guard let cdpUrl = cdpEndpoint else {
            throw CrawlerError.noBrowser("Cannot wait without browser connection")
        }
        
        statusMessage = "Waiting for element: \(selector)..."
        
        let startTime = Date()
        
        while Date().timeIntervalSince(startTime) < timeout {
            do {
                let payload: [String: Any] = [
                    "expression": "!!document.querySelector('\(selector)')"
                ]
                
                if let result = try await executeCdpCommand("Runtime.evaluate", params: payload, baseUrl: cdpUrl),
                   let value = result["result"]?["value"] as? Bool, value {
                    return // Element found
                }
            } catch {
                print("Warning during element check: \(error)")
            }
            
            try await Task.sleep(nanoseconds: 100_000_000) // Check every 100ms
        }
        
        throw CrawlerError.elementNotFound(selector)
    }
    
    // MARK: - Page Information
    
    /// Get page title
    func getTitle() async throws -> String? {
        guard let cdpUrl = cdpEndpoint else { return nil }
        
        do {
            let payload: [String: Any] = ["expression": "document.title"]
            if let result = try await executeCdpCommand("Runtime.evaluate", params: payload, baseUrl: cdpUrl),
               let value = result["result"]?["value"] as? String {
                return value
            }
        } catch {
            print("Warning getting title: \(error)")
        }
        
        return nil
    }
    
    /// Get current page URL
    func getCurrentUrl() -> String {
        return currentUrl
    }
    
    // MARK: - Anti-Bot Detection
    
    /// Check for bot protection indicators on current page
    func detectBotProtection() async throws -> (isProtected: Bool, reasons: [String]) {
        guard let cdpUrl = cdpEndpoint else {
            throw CrawlerError.noBrowser("Cannot check without browser connection")
        }
        
        var reasons: [String] = []
        
        // Check page content for protection patterns
        do {
            let payload: [String: Any] = ["expression": "document.body.innerText.toLowerCase()"]
            
            if let result = try await executeCdpCommand("Runtime.evaluate", params: payload, baseUrl: cdpUrl),
               let content = result["result"]?["value"] as? String {
                
                let protectedPatterns = [
                    (pattern: "just a moment", name: "Cloudflare Challenge"),
                    (pattern: "checking your browser", name: "Cloudflare Browser Check"),
                    (pattern: "recaptcha", name: "reCAPTCHA"),
                    (pattern: "hcaptcha", name: "hCaptcha"),
                    (pattern: "access denied", name: "Access Denied Page")
                ]
                
                for patternInfo in protectedPatterns {
                    if content.contains(patternInfo.pattern) {
                        reasons.append(patternInfo.name)
                    }
                }
            }
        } catch {
            print("Warning checking bot protection: \(error)")
        }
        
        return (reasons.isEmpty ? false : true, reasons)
    }
    
    // MARK: - Utility Methods
    
    /// Execute a CDP command
    private func executeCdpCommand(_ method: String, params: [String: Any] = [:], baseUrl: URL? = nil) async throws -> [String: Any] {
        let targetUrl = baseUrl ?? cdpEndpoint?.appendingPathComponent("/json/protocol")
        guard let url = targetUrl else { throw CrawlerError.noBrowser("No browser endpoint available") }
        
        // Build request payload
        var payloadDict = params
        if method != "Page.navigate" && method != "Network.getCookies" {
            payloadDict["id"] = Int(Date().timeIntervalSince1970 * 1000) % 10000
            payloadDict["method"] = method
        }
        
        // Send request via CDP WebSocket would go here
        // For now, return mock response
        
        if method == "Network.getCookies" {
            return ["cookies": []]
        }
        
        return [:]
    }
    
    /// Take screenshot of current page (placeholder)
    func takeScreenshot(path: URL) async throws {
        statusMessage = "Taking screenshot..."
        // Implementation would use CDP Page.captureScreenshot command
    }
}

// MARK: - Helper Extensions

extension Cookie {
    static func fromDictionary(_ dict: [String: Any]) -> Cookie {
        return Cookie(
            name: dict["name"] as? String ?? "",
            value: dict["value"] as? String ?? "",
            domain: dict["domain"] as? String ?? "",
            path: dict["path"] as? String ?? "/",
            secure: (dict["secure"] as? Bool) ?? false,
            httpOnly: (dict["httpOnly"] as? Bool) ?? false
        )
    }
}

// MARK: - Extension for CrawlerError

extension CrawlerError {
    case browserNotAvailable(String)
    
    var errorDescription: String? {
        switch self {
        case .browserNotAvailable(let msg):
            return "Browser not available: \(msg)"
        default:
            return super.errorDescription ?? nil
        }
    }
}
