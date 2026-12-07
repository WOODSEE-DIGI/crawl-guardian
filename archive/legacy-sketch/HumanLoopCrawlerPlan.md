# Human-in-the-Loop Web Crawler Plan

## Executive Summary
Build a Swift-based web crawler that automatically detects anti-bot protection and pauses, handing control to the user before continuing. This approach is more transparent than commercial "bypass" services.

---

## Architecture Overview

```mermaid
flowchart TD
    A[Start Crawl] --> B{Scan Page}
    B -->|No Protection| C[Extract Content]
    B -->|Anti-Bot Detected| D[Pause & Save State]
    D --> E[Hand Control to User]
    E --> F[User Resolves Challenge]
    F --> G[Resume with Restored Session]
    G --> H{Continue?}
    H -->|Yes| B
    H -->|No| I[End Crawl]
```

---

## Core Components

### 1. AntiBotDetector.swift
```swift
class AntiBotDetector {
    func detectProtection(from html: String) -> ProtectionType?
}
```

### 2. SessionState.swift
```swift
class SessionState {
    var cookies: [HTTPCookie]
    var localStorage: [String: String]
    var sessionToken: String?
    var timestamp: Date
    
    func save(to fileURL: URL) throws
    static func restore(from fileURL: URL) -> SessionState?
}
```

### 3. CrawlerController.swift
```swift
class CrawlerController {
    private let stateManager: StatePersistenceManager
    private var isPaused: Bool = false
    
    func crawl(url: String, pauseHandler: @escaping (SessionState) -> Void) async throws
}
```

---

## Implementation Phases

### Phase 1: State Capture (Week 1-2)
- [ ] Cookie jar implementation
- [ ] localStorage snapshot
- [ ] HTTP headers preservation

### Phase 2: Detection Engine (Week 3-4) 
- [ ] Cloudflare challenge detection
- [ ] CAPTCHA element identification
- [ ] HTTP status code analysis

### Phase 3: Resume Mechanism (Week 5-6)
- [ ] Session restoration from saved state
- [ ] Cookie injection on resume
- [ ] Browser automation for manual resolution

### Phase 4: CLI Interface (Week 7-8)
- [ ] Command-line arguments parsing
- [ ] Status reporting during crawl
- [ ] Pause/resume commands

---

## State Persistence Format
```json
{
  "timestamp": "2024-12-27T10:30:00Z",
  "cookies": [...],
  "localStorage": {"key": "value"},
  "sessionToken": "abc123",
  "protectionType": "cloudflare"
}
```

> [!NOTE] Key Insight
> The critical difference from commercial services: we maintain full control and transparency over the pause/resume process, rather than outsourcing to human farms.
