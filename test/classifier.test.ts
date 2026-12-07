import { describe, expect, test } from "bun:test";
import { classify } from "../src/classifier.ts";

describe("classify", () => {
  test("detects a Cloudflare JS challenge", () => {
    const result = classify({
      tool: "firecrawl_scrape",
      args: { url: "https://example.com/page" },
      output: "<html><title>Just a moment...</title><div id='cf-browser-verification'></div></html>",
    });
    expect(result.isBlock).toBe(true);
    expect(result.kind).toBe("js-challenge");
    expect(result.humanSolvable).toBe(true);
    expect(result.url).toBe("https://example.com/page");
  });

  test("detects a CAPTCHA widget", () => {
    const result = classify({
      tool: "firecrawl_scrape",
      args: { url: "https://example.com/login" },
      output: '<div class="g-recaptcha" data-sitekey="x">Please verify you are human</div>',
    });
    expect(result.isBlock).toBe(true);
    expect(result.kind).toBe("captcha");
    expect(result.recommendedAction).toBe("human-solve");
  });

  test("detects rate limiting and recommends retry", () => {
    const result = classify({
      tool: "firecrawl_scrape",
      args: { url: "https://example.com" },
      output: "Error: HTTP 429 Too Many Requests — retry after 60 seconds",
    });
    expect(result.isBlock).toBe(true);
    expect(result.kind).toBe("rate-limit");
    expect(result.recommendedAction).toBe("retry-with-backoff");
  });

  test("detects an IP ban / 403", () => {
    const result = classify({
      tool: "read-website-fast",
      args: { url: "https://example.com" },
      output: "Error: 403 Forbidden — access denied from your IP",
    });
    expect(result.isBlock).toBe(true);
    expect(result.kind).toBe("ip-ban");
  });

  test("detects authentication failures without offering browser solving", () => {
    const result = classify({
      tool: "firecrawl_search",
      args: {},
      output: "Error: 401 Unauthorized — invalid API key",
    });
    expect(result.isBlock).toBe(true);
    expect(result.kind).toBe("auth");
    expect(result.recommendedAction).toBe("check-credentials");
    expect(result.humanSolvable).toBe(false);
    expect(result.hardStop).toBe(true);
  });

  test("treats a paywall as a hard stop", () => {
    const result = classify({
      tool: "firecrawl_scrape",
      args: { url: "https://example.com/premium" },
      output: "Error: payment required — subscribe to continue reading this article",
    });
    expect(result.isBlock).toBe(true);
    expect(result.hardStop).toBe(true);
  });

  test("does not treat an optional sign-in prompt as a hard stop", () => {
    const result = classify({
      tool: "firecrawl_scrape",
      args: { url: "https://www.booking.com/searchresults.html?ss=Sydney" },
      output: "Error: 403 Forbidden — sign in or register to save 10% on your booking",
    });
    expect(result.isBlock).toBe(true);
    expect(result.hardStop).toBe(false);
  });

  test("does not treat robots.txt or ToS language as a hard stop", () => {
    const result = classify({
      tool: "firecrawl_scrape",
      args: { url: "https://example.com/page" },
      output: "Error: 403 Forbidden — robots.txt disallows bots; terms of service restrict automated access",
    });
    expect(result.isBlock).toBe(true);
    expect(result.hardStop).toBe(false);
  });

  test("classifies Firecrawl document_antibot as anti-bot, not a timeout", () => {
    const result = classify({
      tool: "firecrawl-mcp_firecrawl_scrape",
      args: { url: "https://publicintegrity.org.au/lobbyist-register/" },
      output:
        "Tool 'firecrawl_scrape' execution failed: Scrape aborted after exceeding retry limit (document_antibot).",
    });
    expect(result.isBlock).toBe(true);
    expect(result.kind).toBe("antibot");
    expect(result.recommendedAction).toBe("human-solve");
    expect(result.humanSolvable).toBe(true);
  });

  test("classifies 'all scraping engines failed' with blocking language", () => {
    const result = classify({
      tool: "firecrawl-mcp_firecrawl_scrape",
      args: { url: "https://influencetracker.org/download-datasets" },
      output:
        "Tool 'firecrawl_scrape' execution failed: All scraping engines failed to retrieve content from this URL. Engines tried: [playwright, fetch]. This usually happens when: (1) The URL is invalid or the page doesn't exist (404), (2) The website is blocking automated access, (3) The website is down or unreachable, (4) The page requires authentication. Double check the URL is correct and accessible in a browser.",
    });
    expect(result.isBlock).toBe(true);
    expect(result.kind).toBe("antibot");
    expect(result.recommendedAction).toBe("human-solve");
    expect(result.url).toBe("https://influencetracker.org/download-datasets");
  });

  test("detects timeouts", () => {
    const result = classify({
      tool: "firecrawl_scrape",
      args: { url: "https://example.com" },
      output: "Error: request timed out after 30000ms",
    });
    expect(result.kind).toBe("timeout");
    expect(result.recommendedAction).toBe("retry-with-backoff");
  });

  test("does not flag a normal article that merely mentions CAPTCHA", () => {
    const longArticle =
      "This is a long article about how CAPTCHA systems work and why recaptcha is used on many websites. ".repeat(
        80,
      );
    const result = classify({
      tool: "firecrawl_scrape",
      args: { url: "https://example.com/article" },
      output: longArticle,
    });
    expect(result.isBlock).toBe(false);
  });

  test("does not flag a non-web tool containing the word captcha", () => {
    const result = classify({
      tool: "read",
      args: { file_path: "src/CaptchaView.swift" },
      output: "struct CaptchaView: View { ... }",
    });
    expect(result.isBlock).toBe(false);
  });

  test("does not rewrite shell output that merely contains a URL and 500", () => {
    const result = classify({
      tool: "shell",
      args: { command: "head -c 500 file.csv" },
      output:
        'Entity,Year,Source\n"Australian Energy Producers",2024,https://transparency.aec.gov.au/AnnualDonor/ReturnDetail?returnId=82589\n"$5,500 donated",...',
    });
    expect(result.isBlock).toBe(false);
  });

  test("does not classify browse tool operations as crawler blocks", () => {
    for (const tool of ["browse_handoff", "browse_eval", "browse_snapshot"]) {
      const result = classify({
        tool,
        args: { tab: 123 },
        output: tool === "browse_handoff" ? '{"outcome":"timeout"}' : "eval timed out after 30000 ms",
      });
      expect(result.isBlock).toBe(false);
    }
  });

  test("classifies a generic web tool error as unknown-block", () => {
    const result = classify({
      tool: "firecrawl_map",
      args: { url: "https://example.com" },
      output: "Error: upstream connection reset",
    });
    expect(result.isBlock).toBe(true);
    expect(result.kind).toBe("unknown-block");
    expect(result.recommendedAction).toBe("manual-review");
  });

  test("redacts sensitive URL query parameters", () => {
    const result = classify({
      tool: "firecrawl_scrape",
      args: { url: "https://example.com/a?api_key=SUPERSECRET&page=2" },
      output: "Error: 403 Forbidden",
    });
    expect(result.url).toContain("api_key=REDACTED");
    expect(result.url).not.toContain("SUPERSECRET");
  });

  test("finds a URL in the output when the args contain none", () => {
    const result = classify({
      tool: "firecrawl_scrape",
      args: {},
      output: "Could not scrape https://example.org/blocked (403 Forbidden)",
    });
    expect(result.url).toBe("https://example.org/blocked");
  });
});
