#!/usr/bin/env swift

import SwiftUI

/// Example application demonstrating Human-in-the-Loop Crawler usage
@main
struct HumanLoopCrawlerApp: App {
    @StateObject private var crawlerController = CrawlerController()
    
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(crawlerController)
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("View Documentation") {
                    print("Open README.md for documentation")
                }
            }
        }
    }
}

// MARK: - ContentView

struct ContentView: View {
    @EnvironmentObject var crawlerController: CrawlerController
    
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                // Header
                Text("🔍 Human-in-the-Loop Web Crawler")
                    .font(.largeTitle)
                    .fontWeight(.bold)
                
                // Status Section
                SectionView(
                    title: "Status",
                    content: [
                        "Running": crawlerController.isRunning ? "✅ Yes" : "❌ No",
                        "Current URL": crawlerController.currentUrl,
                        "Page Count": "\(crawlerController.pagesCrawled)",
                        "Status": crawlerController.statusMessage
                    ]
                )
                
                // Controls Section
                HStack(spacing: 16) {
                    Button(action: startCrawl) {
                        Label("Start Crawl", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(crawlerController.isRunning)
                    
                    Button(action: pauseCrawl) {
                        Label("Pause", systemImage: "pause.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!crawlerController.isRunning)
                    
                    Button(action: stopCrawl) {
                        Label("Stop", systemImage: "stop.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .foregroundColor(.red)
                    .disabled(!crawlerController.isRunning)
                }
                
                // Progress View
                if crawlerController.isRunning {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Progress")
                            .font(.headline)
                        
                        ProgressView(value: crawlerController.progressPercentage)
                            .progressViewStyle(.linear)
                        
                        HStack {
                            Spacer()
                            Text("\(Int(crawlerController.progressPercentage))%")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                
                // Detected Issues Section
                if !crawlerController.detectedIssues.isEmpty {
                    SectionView(
                        title: "⚠️ Bot Protection Detected",
                        content: crawlerController.detectedIssues.map { "\($0.reason): \($0.detector.name)" },
                        isWarning: true
                    )
                }
                
                // Recent Crawled URLs
                ScrollView {
                    List(crawlerController.crawledUrls.prefix(10)) { url in
                        Text(url)
                            .font(.caption)
                            .lineLimit(2)
                    }
                }
                .frame(height: 150)
            }
            .padding()
        }
    }
    
    // MARK: - Actions
    
    private func startCrawl() {
        Task.detached(priority: .userInitiated) {
            do {
                try await crawlerController.startCrawling(from: URL(string: "https://example.com")!)
            } catch {
                print("Failed to start crawl: \(error)")
            }
        }
    }
    
    private func pauseCrawl() {
        Task.detached(priority: .userInitiated) {
            await crawlerController.pauseCrawl(forced: true)
        }
    }
    
    private func stopCrawl() {
        Task.detached(priority: .userInitiated) {
            await crawlerController.stopCrawl()
        }
    }
}

// MARK: - SectionView

struct SectionView: View {
    let title: String
    let content: [String]
    var isWarning: Bool = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .foregroundColor(isWarning ? .orange : .primary)
            
            ForEach(content, id: \.self) { item in
                Text(item)
                    .font(.caption)
                    .lineLimit(2)
                    .padding(.leading, 8)
            }
        }
    }
}

// MARK: - Example Usage Code

extension CrawlerController {
    /// Example of how to use the crawler programmatically
    static func exampleUsage() async throws {
        let controller = CrawlerController()
        
        // Start crawling from a seed URL
        try await controller.startCrawling(from: URL(string: "https://example.com")!)
        
        // Monitor progress
        while controller.isRunning {
            print("Current status: \(controller.statusMessage)")
            print("Pages crawled: \(controller.pagesCrawled)")
            
            if let issue = controller.detectedIssues.first {
                print("⚠️  Detected protection: \(issue.reason)")
                // Human can intervene here to resolve the challenge
            }
            
            try await Task.sleep(nanoseconds: 5_000_000_000) // Check every 5 seconds
        }
        
        // Stop when done or manually requested
        await controller.stopCrawl()
    }
}

// MARK: - Preview

#Preview {
    ContentView()
        .environmentObject(CrawlerController())
}
