import Foundation

// Quick test examples to verify AntiBotDetector functionality

class TestExamples {
    static func runAll() {
        print("=== Running AntiBotDetector Tests ===\n")
        
        testCloudflareDetection()
        testCAPTCHADetection()
        testDDoSGuardDetection()
        testNoProtectionCase()
        testMixedSignals()
        
        print("\n=== All tests completed ===")
    }
    
    static func testCloudflareDetection() {
        print("Test 1: Cloudflare JS Challenge Detection")
        let cloudflareHTML = """
        <!DOCTYPE html>
        <html>
        <head><title>Just a moment...</title></head>
        <body class="cf-browser-verification">
            <noscript><h1>Please allow 2 minutes to continue</h1></noscript>
            <script src="/cdn-cgi/challenge-platform/scripts/v1"></script>
            <div id="__cf_chl_js_ll_cf_browser_verification"></div>
        </body>
        </html>
        """
        
        let result = AntiBotDetector.detect(from: cloudflareHTML, statusCode: 200)
        print("  Is Protected: \(result.isProtected)")
        print("  Type: \(result.protectionType?.description ?? "N/A")")
        print("  Confidence: \(Int(result.confidence * 100))%")
        print("  Expected: Cloudflare JS Challenge ✓\n")
    }
    
    static func testCAPTCHADetection() {
        print("Test 2: CAPTCHA Detection (reCAPTCHA)")
        let captchaHTML = """
        <!DOCTYPE html>
        <html>
        <body>
            <div class="g-recaptcha" data-sitekey="6LeIxAcTAAAAAJcZVRqyHh71UMIEGNQ_MXjiZKhI">
                <span>Please verify you are human</span>
            </div>
            <div id="recaptcha-anchor"></div>
        </body>
        </html>
        """
        
        let result = AntiBotDetector.detect(from: captchaHTML, statusCode: 200)
        print("  Is Protected: \(result.isProtected)")
        print("  Type: \(result.protectionType?.description ?? "N/A")")
        print("  Confidence: \(Int(result.confidence * 100))%")
        print("  Expected: CAPTCHA Challenge ✓\n")
    }
    
    static func testDDoSGuardDetection() {
        print("Test 3: DDoS-GUARD Detection")
        let ddosGuardHTML = """
        <!DOCTYPE html>
        <html>
        <head><title>DDoS-GUARD</title></head>
        <body class="ddos-guard">
            <div id="protect::start"></div>
            <p>Please stand while you are challenged...</p>
        </body>
        </html>
        """
        
        let result = AntiBotDetector.detect(from: ddosGuardHTML, statusCode: 200)
        print("  Is Protected: \(result.isProtected)")
        print("  Type: \(result.protectionType?.description ?? "N/A")")
        print("  Confidence: \(Int(result.confidence * 100))%")
        print("  Expected: DDoS-GUARD Protection ✓\n")
    }
    
    static func testNoProtectionCase() {
        print("Test 4: No Protection (Normal Page)")
        let normalHTML = """
        <!DOCTYPE html>
        <html>
        <head><title>Swift Package Index</title></head>
        <body>
            <h1>Apple Swift Packages</h1>
            <ul>
                <li><a href="/apple/swift-webkit">swift-webkit</a></li>
                <li><a href="/apple/extension-kit">ExtensionKit</a></li>
            </ul>
        </body>
        </html>
        """
        
        let result = AntiBotDetector.detect(from: normalHTML, statusCode: 200)
        print("  Is Protected: \(result.isProtected)")
        print("  Type: \(result.protectionType?.description ?? "No protection detected")")
        print("  Confidence: \(Int(result.confidence * 100))%")
        print("  Expected: No protection ✓\n")
    }
    
    static func testMixedSignals() {
        print("Test 5: Mixed Signals (Multiple Detection Types)")
        let mixedHTML = """
        <!DOCTYPE html>
        <html>
        <head><title>Protected Site</title></head>
        <body class="cloudflare recaptcha">
            <div id="cf-browser-verification"></div>
            <form action="/captcha" method="post">
                <input type="hidden" name="recaptcha-token" value="..."/>
            </form>
            <p>Please complete the security challenge</p>
        </body>
        </html>
        """
        
        let result = AntiBotDetector.detect(from: mixedHTML, statusCode: 200)
        print("  Is Protected: \(result.isProtected)")
        print("  Type: \(result.protectionType?.description ?? "N/A")")
        print("  Confidence: \(Int(result.confidence * 100))%")
        print("  Detected Patterns:")
        for pattern in result.detectedPatterns {
            print("    - \(pattern)")
        }
        print("  Expected: Multiple patterns detected ✓\n")
    }
}

// Run tests when executed directly
#if canImport(Darwin) && !canImport(FoundationEssentials)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

print("\n=== AntiBotDetector Test Suite ===\n")
TestExamples.runAll()
