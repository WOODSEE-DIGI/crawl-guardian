# Human-in-the-Loop Web Crawler

A Swift package that detects anti-bot protection and pauses, handing control to the user before continuing. Unlike commercial "bypass" services that use human farms, this makes the pause explicit and transparent.

## Overview

### Core Philosophy

Commercial crawlers claim "anti-bot bypass guarantees" but often rely on hidden human farms. This project takes a different approach:

- **Explicit Pause**: When anti-bot protection is detected, crawling stops immediately
- **State Capture**: Full session state (cookies, localStorage) is saved for restoration
- **Human Resolution**: User resolves the challenge manually or via automated browser
- **Resume with State**: Crawling continues from where it left off with restored session

### Architecture

```
Scrape → Detect Anti-Bot → Pause & Save State → Human Resolves → Resume with Restored Session
```

## Components

### 1. `AntiBotDetector.swift`

Detects anti-bot protection signals in web responses:

- **CAPTCHA** (reCAPTCHA, hCaptcha, Turnstile)
- **Cloudflare JS challenges** (Browser verification pages)
- **DDoS-GUARD / DDoS-PROTECT**
- **Rate limiting** (HTTP 429 responses)
- **IP bans** (HTTP 403 with protection indicators)
- **Suspicious activity checks**

```swift
let detection = AntiBotDetector.detect(
    from: html, 
    statusCode: 200, 
    headers: headers
)

if detection.isProtected && detection.confidence > 0.6 {
    // Pause and request human intervention
}
```

### 2. `SessionState.swift`

Captures and restores session state for resuming after pause:

- **Cookies** (session tokens, tracking cookies)
- **LocalStorage data** (user preferences, cached data)
- **Request headers** (User-Agent, custom headers)
- **Current URL** for resume point

```swift
let state = SessionState(
    url: "https://swiftpackageindex.com",
    cookies: capturedCookies,
    localStorageData: capturedLocalStorage,
    headers: currentHeaders
)

// Save to disk for later restoration
SessionStateManager.shared.save(state)
```

### 3. `CrawlerController.swift`

Main coordinator that manages crawling lifecycle with pause/resume:

- State machine (idle → running → paused → completed/error)
- Integration points for network fetching (URLSession, Playwright, etc.)
- Async/await workflow
- SwiftUI ObservableObject for UI integration

## Usage

### Basic Usage

```swift
import HumanLoopCrawler

let controller = CrawlerController()

// Observe state changes
controller.$state.subscribe { newState in
    switch newState {
        case .paused(let signal, let session):
            print("PAUSED: \(signal.reason)")
            // Trigger UI to show pause dialog
            
        case .error(let error):
            print("ERROR: \(error.localizedDescription)")
            
        default:
            break
    }
}

// Start crawling
controller.startCrawling(url: "https://swiftpackageindex.com")
```

### Resuming After Human Intervention

```swift
// After user resolves CAPTCHA or passes challenge
Task {
    controller.resumeAfterHumanResolution()
}
```

## Integration with Browser Automation

To capture cookies and localStorage from a browser session (Playwright, WebDriver, etc.):

```swift
let state = SessionState.captureFromBrowser(
    cookies: await playwright.cookies(),  // Get from browser API
    localStorage: await page.evaluate("Object.entries(localStorage)"),
    currentUrl: await page.url()
)

// Save before pause
SessionStateManager.shared.save(state)
```

## Project Structure

```
HumanInLoopCrawler/
├── Sources/HumanInLoopCrawler/
│   ├── AntiBotDetector.swift    # Pattern detection for anti-bot signals
│   ├── SessionState.swift       # State capture and restoration
│   └── CrawlerController.swift  # Main coordinator with pause/resume
├── Tests/HumanInLoopCrawlerTests/
│   └── HumanInLoopCrawlerTests.swift
└── README.md
```

## Next Steps (Phase 2)

1. **Network Integration**: Connect to URLSession or Playwright for actual HTTP fetching
2. **Playwright Integration**: Full browser automation with state capture/resume
3. **Command-Line Interface**: Terminal UI for manual intervention workflow
4. **Swift Package Manager dependencies**: Add HTMLParser, CombineExt, etc.

## License

MIT - Free for personal and commercial use

## Contributing

This is an open project. The goal is to build a transparent alternative to "bypass" services that hide human labor behind paid subscriptions.
