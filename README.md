# Crawl Guardian

A universal human-in-the-loop layer for web crawling/search tools in OpenCode.

When **any** tool call is rejected or challenged, Crawl Guardian explains why and offers an explicit manual bypass, so a blocked URL does not simply end the search. It never solves CAPTCHAs automatically.

## Why this exists

The original 2026-05 plan in `archive/legacy-sketch/` was a standalone Swift crawler that never compiled. A 2026-11 decision salvaged only its detection table and pause/resume idea. This project is the rebuilt version: instead of being one more crawler, it observes **all** crawler/search MCP tools at the OpenCode tool layer.

Installed tools it applies to include `firecrawl-mcp`, `read-website-fast`, `playwright`, `browse`, and built-in web search. Classification is based on the tool name plus the result text, so newly added MCP servers are covered without configuration.

## How it works

1. OpenCode's V1 `tool.execute.after` hook receives every tool result.
2. The pure classifier in `src/classifier.ts` decides whether the result is a block/challenge, what kind, confidence, evidence, and target URL.
3. A real block is rewritten into a report: tool, URL, verdict, evidence, challenge ID, and next step. The original output is preserved (truncated) below it.
4. A challenge record (10-minute TTL, 5-minute dedupe window) is kept in memory.
5. Unless the failure is a login/payment wall, the plugin injects a rate-limited continuation prompt into the session so the agent routes around the block instead of stopping at the report: try `read_website`, then the visible browser, then continue the original task.

### Companion tools

| Tool | Purpose |
| --- | --- |
| `crawl_guardian_status` | List recent challenges with IDs and status |
| `crawl_guardian_open` | Open the blocked URL in your visible browser |
| `crawl_guardian_solved` | Mark it solved and get continuation instructions |
| `crawl_guardian_retry` | Backoff/retry plan for rate limits, timeouts, upstream errors |
| `crawl_guardian_cancel` | Explicitly stop trying that URL |

### Structured handoff

`crawl_guardian_open` now returns exact steps for a browser-based handoff: open the URL in a `browse` tab with `keepVisible: true, keepOpen: true`, draw an orange border and alert banner with `browse.eval`, then call `browse.handoff` with a message and a **Continue** button. When the user presses Continue, the agent re-reads the tab and continues the task. This uses the existing `browse` MCP — no new dependencies. (Sites cannot be iframed into a normal web page because of frame-blocking headers, which is why this uses a real browser tab.)

Relevant `browse` settings (verify with `browse.settings()` while the extension is connected):

| Setting | Current value | Effect on handoff |
| --- | --- | --- |
| `handoffNotifications` | `always` | System notification on every handoff (was `recording`: only while tab was recorded). |
| `window` | `current` | Agent tabs open in your window, not a separate unfocused one. |
| `grouping` / `groupCollapse` | `shared` / `auto` | Shared tab groups can be folded away; `keepVisible` in the handoff plan keeps this tab in front. |
| `idleMinutes` | `10` | Agent tabs auto-close after 10 minutes idle; `keepOpen` prevents that. |

Agent tabs never steal focus by design, so the notification plus the orange-bordered tab are the cues. The handoff tab lives in whichever browser the `browse` extension is paired with (a Chrome-family browser here, id `chrome-shootysacstudio`); if the extension is offline, no card can appear. Separately, `crawl_guardian_open` also calls macOS `open`, which uses your system default (Safari here) — that is a convenience tab, not the one with the Continue card.

Classification drives the continuation:

- **CAPTCHA / JS challenge / IP block** → human solves in the browser; content is then captured from that same browser session via the `browse` MCP or Playwright and merged into the crawl.
- **Rate limit / timeout / upstream error** → retry with backoff and reduced concurrency; no human needed.
- **Auth failure** → fix credentials; a browser will not help.

## Install

The plugin is registered in `~/.config/opencode/opencode.jsonc`:

The configured path must be a **directory** (OpenCode rejects a direct `.ts` path):

```jsonc
"plugin": [
  "./plugins/rules-and-secrets.ts",
  "/absolute/path/to/HumanInLoopCrawler/plugin"
]
```

Config changes apply live; use `/reload` if needed.

## Verification

```bash
cd /absolute/path/to/HumanInLoopCrawler
bun test
bun run check
```

## Observed behaviour

A real test against `https://publicintegrity.org.au/lobbyist-register/` returned Firecrawl's `document_antibot` error. The hook reported it as anti-bot protection with the offending URL and offered the manual handoff. The page loaded normally in the user's browser with no CAPTCHA, and `read_website` (read-website-fast) fetched it successfully. Upstream anti-bot signals can be conservative; the report now recommends trying another crawler tool before opening the browser.

## Limits and notes

- Challenge records are in memory only; they disappear when the OpenCode service restarts. This avoids persisting URLs that may contain session tokens.
- URL query parameters whose names look sensitive (`key`, `token`, `auth`, `sig`, `session`, etc.) are redacted in reports.
- Detection is heuristic. It deliberately requires a web/crawler tool name (or an explicit HTTP status) so reading source code that mentions "captcha" does not trigger it. False positives/negatives should be fixed in `src/classifier.ts` with a test.
- The human-solve path depends on the agent using `browse` or Playwright to capture the page after the user marks it solved; a fully self-contained dedicated browser profile is a possible next step.
- **Hard stop:** only login/payment walls (and failed MCP credentials) stop the search. Robots.txt and ToS language are reported but do not halt; per user policy the hard stop is login or payment only.
- Nothing here bypasses a paywall, logs in for you, or solves a CAPTCHA programmatically.

## License

PolyForm Noncommercial 1.0.0. See [LICENSE](LICENSE).
