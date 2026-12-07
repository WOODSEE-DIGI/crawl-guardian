import Foundation

/// Detects anti-bot protection signals in web responses
class AntiBotDetector {
    
    struct DetectionResult {
        let isProtected: Bool
        let protectionType: ProtectionType?
        let confidence: Double
        let detectedPatterns: [String]
        let htmlSnippet: String
        
        var reason: String {
            guard let type = protectionType else { return "No protection detected" }
            return "\(type.description) (confidence: \(Int(confidence * 100))%)"
        }
    }
    
    enum ProtectionType: String, CustomStringConvertible {
        case captcha = "CAPTCHA Challenge"
        case cloudflareJS = "Cloudflare JS Challenge"
        case ddosProtect = "DDoS-GUARD / DDOS-PROTECT"
        case rateLimit = "Rate Limiting (429)"
        case ipBan = "IP Ban Detected"
        case browserChallenge = "Browser Verification Required"
        case suspiciousActivity = "Suspicious Activity Check"
        
        var description: String {
            switch self {
                case .captcha: return "CAPTCHA Challenge"
                case .cloudflareJS: return "Cloudflare JS Challenge"
                case .ddosProtect: return "DDoS-GUARD Protection"
                case .rateLimit: return "Rate Limiting (429)"
                case .ipBan: return "IP Ban Detected"
                case .browserChallenge: return "Browser Verification Required"
                case .suspiciousActivity: return "Suspicious Activity Check"
            }
        }
    }
    
    private static let captchaPatterns = [
        "recaptcha", "hcaptcha", "google recaptcha",
        "verify you are human", "please complete the security challenge",
        "cloudflare recaptcha", "turnstile", "i am not a robot"
    ]
    
    private static let cloudflarePatterns = [
        "cf-browser-verification", "challenge.js", "__cf_chl_js_ll",
        "please allow 2 minutes", "just a moment", "detailed challenge page"
    ]
    
    private static let ddosGuardPatterns = [
        "ddos-guard", "protect::start", "please stand while you are challenged"
    ]
    
    private static let browserChallengePatterns = [
        "_cf_chl_opt", "__cf_chl_rtba", "_twcclt",
        "please run some code to prove you are not a bot"
    ]
    
    private static let suspiciousActivityPatterns = [
        "suspicious activity detected", "unusual traffic",
        "access denied due to suspected violation"
    ]
    
    static func detect(from html: String, statusCode: Int? = nil, headers: [String: String] = [:]) -> DetectionResult {
        var detectedPatterns: [String] = []
        var protectionType: ProtectionType?
        
        if checkPatterns(captchaPatterns, html) {
            detectedPatterns.append("CAPTCHA patterns")
            protectionType = .captcha
        }
        if checkPatterns(cloudflarePatterns, html) {
            detectedPatterns.append("Cloudflare JS challenge")
            protectionType = .cloudflareJS
        }
        if checkPatterns(ddosGuardPatterns, html) {
            detectedPatterns.append("DDoS-GUARD patterns")
            protectionType = .ddosProtect
        }
        if checkPatterns(browserChallengePatterns, html) {
            detectedPatterns.append("Browser challenge patterns")
            protectionType = .browserChallenge
        }
        if checkPatterns(suspiciousActivityPatterns, html) {
            detectedPatterns.append("Suspicious activity indicators")
            protectionType = .suspiciousActivity
        }
        
        if statusCode == 429 {
            detectedPatterns.append("Rate limit response (429)")
            protectionType = .rateLimit
        } else if statusCode == 403 {
            detectedPatterns.append("Access denied (403) - possible IP ban")
            protectionType = .ipBan
        }
        
        return DetectionResult(
            isProtected: !detectedPatterns.isEmpty,
            protectionType: protectionType,
            confidence: calculateConfidence(html, statusCode: statusCode),
            detectedPatterns: detectedPatterns,
            htmlSnippet: String(html.prefix(5000))
        )
    }
    
    static func createPauseSignal(for detection: DetectionResult) -> PauseSignal {
        return PauseSignal(
            type: detection.protectionType ?? .browserChallenge,
            reason: detection.reason,
            confidence: detection.confidence,
            htmlSnippet: detection.htmlSnippet,
            timestamp: Date()
        )
    }
    
    private static func checkPatterns(_ patterns: [String], _ content: String) -> Bool {
        let lowercased = content.lowercased()
        return patterns.contains { pattern in
            lowercased.contains(pattern.lowercased())
        }
    }
    
    private static func calculateConfidence(_ html: String, statusCode: Int?) -> Double {
        var score: Double = 0.5
        
        let patternCount = [
            captchaPatterns, cloudflarePatterns, ddosGuardPatterns,
            browserChallengePatterns, suspiciousActivityPatterns
        ].reduce(0) { count, patterns in
            count + (checkPatterns(patterns, html) ? 1 : 0)
        }
        
        score += min(Double(patternCount) * 0.15, 0.4)
        
        if statusCode == 429 { score += 0.3 }
        else if statusCode == 403 { score += 0.2 }
        
        return min(score, 1.0)
    }
}

struct PauseSignal {
    let type: AntiBotDetector.ProtectionType
    let reason: String
    let confidence: Double
    let htmlSnippet: String
    let timestamp: Date
    
    var debugInfo: String {
        """
        === PAUSE SIGNAL ===
        Type: \(type.description)
        Reason: \(reason)
        Confidence: \(Int(confidence * 100))%
        Time: \(timestamp, format: ISO8601FormatStyle())
        
        HTML Snippet (first 2KB):
        """ + String(htmlSnippet.prefix(2048).prefix(1000)) + "\n=== END PAUSE SIGNAL ==="
    }
}

#if DEBUG
extension AntiBotDetector {
    static func demoExamples() {
        let cloudflareExample = """
        <html>
        <div id="cf-browser-verification">
            <h1>Just a moment...</h1>
            <script src="/cdn-cgi/challenge-platform/scripts/redirect.js"></script>
        </div>
        </html>
        """
        
        let captchaExample = """
        <html>
        <div class="g-recaptcha" data-sitekey="...">
            <span>Please verify you are human</span>
        </div>
        </html>
        """
        
        print("=== Cloudflare Example ===")
        let result1 = AntiBotDetector.detect(from: cloudflareExample, statusCode: 200)
        print(result1.reason)
        
        print("\n=== CAPTCHA Example ===")
        let result2 = AntiBotDetector.detect(from: captchaExample, statusCode: 200)
        print(result2.reason)
    }
}
#endif
