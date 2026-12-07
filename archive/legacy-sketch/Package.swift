// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "HumanInLoopCrawler",
    platforms: [
        .macOS(.v13),
        .iOS(.v16)
    ],
    products: [
        // Library
        .library(
            name: "HumanLoopCrawler",
            targets: ["HumanLoopCrawler"]
        ),
        
        // Application (for testing/demo purposes)
        .executable(
            name: "crawler-demo",
            targets: ["crawler-demo"]
        )
    ],
    dependencies: [
        // Chrome DevTools Protocol support
        .package(url: "https://github.com/swift-server/swift-cdp.git", from: "0.1.0"),
        
        // Async HTTP client (for CDP WebSocket)
        .package(url: "https://github.com/apple/swift-async-algorithms.git", from: "1.0.0")
    ],
    targets: [
        // Core library with all crawling functionality
        .target(
            name: "HumanLoopCrawler",
            dependencies: [
                .product(name: "AsyncHTTPClient", package: "async-http-client"),
                .product(name: "SwiftCDP", package: "swift-cdp")
            ],
            path: "Sources/HumanLoopCrawler"
        ),
        
        // Test targets
        .testTarget(
            name: "HumanLoopCrawlerTests",
            dependencies: ["HumanLoopCrawler"],
            path: "Tests/HumanLoopCrawlerTests"
        ),
        
        // Demo executable showing usage examples
        .executableTarget(
            name: "crawler-demo",
            dependencies: [
                .target(name: "HumanLoopCrawler"),
                .product(name: "SwiftCDP", package: "swift-cdp")
            ],
            path: "Sources/crawler-demo"
        )
    ]
)
