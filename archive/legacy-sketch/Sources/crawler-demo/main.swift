#!/usr/bin/env swift

import Foundation
import HumanLoopCrawler

// MARK: - Demo Runner

@main
struct CrawlerDemo {
    static func main() async throws {
        print("🔍 Human-in-the-Loop Web Crawler - Demo")
        print("=" * 50)
        
        let controller = CrawlerController()
        
        // Configure crawler with custom settings
        var config = CrawlerConfig.default
        config.maxDepth = 2
        config.delayBetweenRequests = 2.0
        config.userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36"
        
        // Start crawling from example.com
        let seedUrl = URL(string: "https://example.com")!
        print("\n📍 Starting crawl from: \(seedUrl)")
        
        try await controller.startCrawling(from: seedUrl, config: config)
        
        // Monitor progress in a loop
        while controller.isRunning {
            try await Task.sleep(nanoseconds: 3_000_000_000) // Check every 3 seconds
            
            print("\n📊 Status Update:")
            print("   • Running: \(controller.isRunning)")
            print("   • Pages crawled: \(controller.pagesCrawled)")
            print("   • Current URL: \(controller.currentUrl.prefix(50))")
            print("   • Progress: \(Int(controller.progressPercentage))%")
            
            // Check for bot protection detection
            if let detected = controller.detectedIssues.first {
                print("\n⚠️  BOT PROTECTION DETECTED!")
                print("   • Type: \(detected.reason)")
                print("   • Detector: \(detected.detector.name)")
                
                // At this point, a human could intervene to resolve the challenge
                let response = await promptUserForAction()
                switch response {
                case .pause:
                    await controller.pauseCrawl(forced: true)
                case .continueWithDelay:
                    config.delayBetweenRequests *= 2.0
                    print("   • Increased delay to \(config.delayBetweenRequests)s")
                case .stop:
                    await controller.stopCrawl()
                default:
                    break
                }
            }
        }
        
        // Crawl completed or stopped
        print("\n✅ Crawl Completed!")
        print("   • Total pages: \(controller.pagesCrawled)")
        print("   • Time taken: \(Int(controller.crawlDuration))s")
        
        #if DEBUG
        if let lastState = controller.lastCapturedState {
            do {
                try lastState.save(to: URL(fileURLWithPath: "/tmp/final_state.json"))
                print("   • State saved to /tmp/final_state.json")
            } catch {
                print("   • Failed to save state: \(error)")
            }
        }
        #endif
        
        print("\n" + "=" * 50)
    }
    
    /// Prompt user for action when bot protection is detected
    private static func promptUserForAction() async -> CrawlerDemo.UserAction {
        // In a real app, this would interact with UI or terminal input
        // For demo purposes, we'll just return .continue
        print("\n👤 Human intervention required (demo returns .continue)")
        return .continue
    }
}

// MARK: - User Action Enum

extension CrawlerDemo {
    enum UserAction {
        case pause
        case continueWithDelay
        case stop
        case continue
    }
}

// MARK: - String Extension for Demo

extension String {
    static func * (lhs: Int, rhs: String) -> String {
        return String(repeating: rhs, count: lhs)
    }
}
