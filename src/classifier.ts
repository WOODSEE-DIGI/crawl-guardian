/**
 * Pure, dependency-free classifier for crawler/search tool failures.
 *
 * It never solves anything. It only decides whether a tool result looks like
 * a block/challenge, why, and what a human could do about it.
 */

export type BlockKind =
  | "antibot"
  | "captcha"
  | "js-challenge"
  | "rate-limit"
  | "ip-ban"
  | "auth"
  | "timeout"
  | "server-error"
  | "unknown-block";

export type RecommendedAction =
  | "human-solve"
  | "retry-with-backoff"
  | "check-credentials"
  | "manual-review";

export interface Classification {
  isBlock: boolean;
  kind: BlockKind | null;
  title: string;
  confidence: number;
  evidence: string[];
  url: string | null;
  recommendedAction: RecommendedAction | null;
  humanSolvable: boolean;
  /** Login/payment walls are the only hard stop (per user policy). */
  hardStop: boolean;
}

export interface ClassifyInput {
  tool: string;
  args?: unknown;
  output: string;
}

type Signal = {
  kind: BlockKind;
  pattern: RegExp;
  label: string;
  weight: number;
};

const SIGNALS: Signal[] = [
  {
    kind: "antibot",
    pattern:
      /document[_-]?antibot|anti[_-]?bot|bot detection|detected as a bot|block(?:ed|ing) by bot|blocking automated access|website is blocking|bot protection/i,
    label: "Crawler reported anti-bot protection",
    weight: 0.6,
  },
  {
    kind: "unknown-block",
    pattern: /all scraping engines failed|engines tried|failed to retrieve|could not retrieve/i,
    label: "All fetch engines failed",
    weight: 0.35,
  },
  {
    kind: "captcha",
    pattern:
      /\brecaptcha\b|\bhcaptcha\b|\bturnstile\b|cf-turnstile|\bcaptcha\b|verify (?:you are|that you are) (?:a )?human|i am not a robot|complete the security challenge/i,
    label: "CAPTCHA widget or prompt",
    weight: 0.45,
  },
  {
    kind: "js-challenge",
    pattern:
      /just a moment|cf-browser-verification|__cf_chl|cdn-cgi\/challenge|checking your browser|browser verification|enable javascript|ddos-guard|ddos-protect|protect::start|please stand while|prove you are not a bot/i,
    label: "JavaScript / browser verification challenge",
    weight: 0.45,
  },
  {
    kind: "rate-limit",
    pattern:
      /\b429\b|too many requests|rate[ -]?limit|quota exceeded|retry[ -]after|credits? (?:exceeded|exhausted)|daily limit/i,
    label: "Rate limit / quota",
    weight: 0.4,
  },
  {
    kind: "ip-ban",
    pattern:
      /\b403\b|access denied|\bforbidden\b|ip (?:has been )?blocked|your ip|not authorized|blocked by (?:cloudflare|waf)/i,
    label: "Access denied / IP block",
    weight: 0.35,
  },
  {
    kind: "auth",
    pattern:
      /\b401\b|unauthorized|invalid api key|authentication failed|invalid token|missing credentials|invalid credentials/i,
    label: "Authentication failure",
    weight: 0.4,
  },
  {
    kind: "timeout",
    pattern: /\betimedout\b|timeout|timed out|time[ -]out|abort(?:ed)? after/i,
    label: "Timeout",
    weight: 0.35,
  },
  {
    kind: "server-error",
    pattern: /\b50[023]\b|bad gateway|service unavailable|internal server error|upstream error/i,
    label: "Upstream server error",
    weight: 0.3,
  },
];

const TITLES: Record<BlockKind, string> = {
  antibot: "Anti-bot protection detected by crawler",
  captcha: "CAPTCHA challenge",
  "js-challenge": "Browser / JavaScript challenge",
  "rate-limit": "Rate limited",
  "ip-ban": "Access denied / IP block",
  auth: "Authentication failure",
  timeout: "Request timed out",
  "server-error": "Target server error",
  "unknown-block": "Unclassified crawler failure",
};

const ACTIONS: Record<BlockKind, RecommendedAction> = {
  antibot: "human-solve",
  captcha: "human-solve",
  "js-challenge": "human-solve",
  "rate-limit": "retry-with-backoff",
  "ip-ban": "human-solve",
  auth: "check-credentials",
  timeout: "retry-with-backoff",
  "server-error": "retry-with-backoff",
  "unknown-block": "manual-review",
};

const HARD_STOP =
  /paywall|subscribe to (?:continue|read)|payment required|login required|log ?in required|sign ?in required|authentication required|please log ?in|please sign ?in|restricted to (?:members|subscribers)|behind a login/i;

const HUMAN_SOLVABLE = new Set<BlockKind>([
  "antibot",
  "captcha",
  "js-challenge",
  "ip-ban",
  "unknown-block",
]);

/** Tools whose results are worth inspecting. Deliberately narrow to avoid false positives. */
const WEB_TOOL =
  /firecrawl|crawl|scrape|search|browse|browser|playwright|website|websearch|web[_-]?fetch|fetch|http|url|extract|parse|map|interact|research/i;

const SENSITIVE_PARAM =
  /(key|token|secret|auth|sig|signature|password|session|cookie|credential)/i;

const ERROR_PREFIX =
  /^\s*(?:error|failed|could not|unable to|request failed|exception)/i;

function safeUrl(raw: string | null): string | null {
  if (!raw) return null;
  try {
    const url = new URL(raw);
    if (url.protocol !== "http:" && url.protocol !== "https:") return null;
    if (url.username || url.password) {
      url.username = "";
      url.password = "";
    }
    for (const name of [...url.searchParams.keys()]) {
      if (SENSITIVE_PARAM.test(name)) url.searchParams.set(name, "REDACTED");
    }
    return url.toString();
  } catch {
    return null;
  }
}

function findUrl(value: unknown, depth = 0): string | null {
  if (depth > 4 || value == null) return null;
  if (typeof value === "string") {
    const found = value.match(/https?:\/\/[^\s"'<>)\]}]+/);
    return found ? found[0].replace(/[.,;:]+$/, "") : null;
  }
  if (Array.isArray(value)) {
    for (const item of value) {
      const found = findUrl(item, depth + 1);
      if (found) return found;
    }
    return null;
  }
  if (typeof value === "object") {
    const record = value as Record<string, unknown>;
    for (const key of ["url", "urls", "uri", "target", "href", "link"]) {
      if (key in record) {
        const found = findUrl(record[key], depth + 1);
        if (found) return found;
      }
    }
    for (const item of Object.values(record)) {
      const found = findUrl(item, depth + 1);
      if (found) return found;
    }
  }
  return null;
}

function noBlock(url: string | null): Classification {
  return {
    isBlock: false,
    kind: null,
    title: "",
    confidence: 0,
    evidence: [],
    url,
    recommendedAction: null,
    humanSolvable: false,
    hardStop: false,
  };
}

export function classify(input: ClassifyInput): Classification {
  const tool = String(input.tool ?? "");
  const output = String(input.output ?? "");
  const toolLower = tool.toLowerCase();
  // browse_* are browser-control tools (tabs, eval, handoff). Their operational
  // errors are UI/transport results, not crawler blocks, even though browse can
  // be used to fetch a page.
  if (toolLower.startsWith("browse_")) return noBlock(findUrl(input.args));
  const webTool = WEB_TOOL.test(toolLower);
  const url = safeUrl(findUrl(input.args) ?? findUrl(output));

  // Only crawler/search tools are in scope. Inspecting arbitrary tool output
  // (e.g. shell commands or file reads) produces false positives on data that
  // merely contains a status-like number or a URL.
  if (!webTool) return noBlock(url);

  const lower = output.toLowerCase();
  const perKind = new Map<BlockKind, { score: number; evidence: string[] }>();

  for (const signal of SIGNALS) {
    const match = lower.match(signal.pattern);
    if (!match) continue;
    const entry = perKind.get(signal.kind) ?? { score: 0, evidence: [] };
    entry.score += signal.weight;
    for (const text of match.slice(0, 3)) {
      const cleaned = text.trim();
      if (cleaned && !entry.evidence.includes(cleaned)) entry.evidence.push(cleaned);
    }
    perKind.set(signal.kind, entry);
  }

  const hasStatus = /\b(?:401|403|429|500|502|503)\b/.test(output);
  const errorLike =
    ERROR_PREFIX.test(output) ||
    /\b(?:error|exception):\s/i.test(output.slice(0, 200)) ||
    /\b(?:execution failed|failed to|failed:|unreachable|cannot retrieve)\b/i.test(output.slice(0, 400));

  let confidence = 0;
  for (const entry of perKind.values()) confidence += entry.score;
  if (perKind.size > 1) confidence += 0.08;
  if (errorLike) confidence += 0.12;

  const shortOutput = output.length <= 3000;
  if (!shortOutput && !hasStatus) confidence -= 0.35;

  if (webTool && perKind.size === 0 && errorLike) {
    perKind.set("unknown-block", { score: 0.35, evidence: ["tool returned an error"] });
    confidence = Math.max(confidence, 0.35);
  }

  confidence = Math.max(0, Math.min(1, confidence));
  if (perKind.size === 0 || confidence < 0.3) return noBlock(url);

  let kind: BlockKind = "unknown-block";
  let bestScore = -1;
  for (const [candidate, entry] of perKind) {
    if (entry.score > bestScore) {
      bestScore = entry.score;
      kind = candidate;
    }
  }

  const primary = perKind.get(kind)!;
  const evidence = [...primary.evidence];
  for (const [otherKind, entry] of perKind) {
    if (otherKind === kind) continue;
    for (const item of entry.evidence) {
      if (evidence.length >= 5) break;
      if (!evidence.includes(item)) evidence.push(item);
    }
  }

  return {
    isBlock: true,
    kind,
    title: TITLES[kind],
    confidence: Math.round(confidence * 100) / 100,
    evidence: evidence.slice(0, 5),
    url,
    recommendedAction: ACTIONS[kind],
    humanSolvable: HUMAN_SOLVABLE.has(kind),
    hardStop: kind === "auth" || HARD_STOP.test(output),
  };
}
