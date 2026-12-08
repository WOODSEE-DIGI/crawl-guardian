import { spawn } from "node:child_process";
import type { ChallengeRecord } from "./challenges.ts";

/**
 * Open a URL in the user's real, visible browser. The user already has
 * sessions and (possibly) solved challenges there, which is the best chance
 * of clearing a CAPTCHA without automated solving.
 */
export function openUrlInBrowser(url: string): void {
  let parsed: URL;
  try {
    parsed = new URL(url);
  } catch {
    throw new Error("Challenge has no valid URL to open.");
  }
  if (parsed.protocol !== "http:" && parsed.protocol !== "https:") {
    throw new Error("Only http/https URLs may be opened in the browser.");
  }

  // Argument array, no shell: URL contents cannot become commands.
  const child = spawn("open", [parsed.toString()], {
    detached: true,
    stdio: "ignore",
  });
  child.on("error", () => {
    /* The caller reports success by asking the user to check the browser. */
  });
  child.unref();
}

export function retryInstruction(challenge: ChallengeRecord, delaySeconds = 30): string {
  const args = JSON.stringify(challenge.args ?? {});
  const isRateLimit = challenge.classification.kind === "rate-limit";
  return [
    `Retry the original request with backoff (wait ${delaySeconds}s first).`,
    `Original tool: \`${challenge.tool}\``,
    `Original arguments: ${args}`,
    isRateLimit
      ? "Reduce concurrency, respect any Retry-After value, and retry once."
      : "Retry once. If it is blocked again, do not loop — report the new challenge.",
    "If the page content is what matters, prefer the browser capture path instead.",
  ].join("\n");
}

export function localCaptureInstruction(challenge: ChallengeRecord): string {
  const url = challenge.url ?? "the challenge URL";
  return [
    `The human has cleared the challenge in the visible browser for: ${url}`,
    "Continue the crawl from that page instead of re-running the blocked tool.",
    "Use the `browse` MCP on that already-open tab (snapshot / eval) or a Playwright",
    "session attached to the same browser profile to capture the rendered content.",
    "Return that content as the result for this step. Do not re-run the blocked",
    "tool for this URL unless the human explicitly asks for a retry.",
    "",
    handoffPlan(challenge),
  ].join("\n");
}

const BORDER_EXPRESSION = `(() => {
  const root = document.documentElement;
  root.style.outline = '8px solid #f59e0b';
  root.style.outlineOffset = '-8px';
  const bar = document.createElement('div');
  bar.textContent = 'CRAWL GUARDIAN: your help is needed here. Solve any challenge, then press Continue.';
  Object.assign(bar.style, {
    position: 'fixed', top: '0', left: '0', right: '0', zIndex: '2147483647',
    background: '#f59e0b', color: '#111111', padding: '10px',
    font: '600 14px system-ui', textAlign: 'center',
  });
  document.body.appendChild(bar);
  return 'border and alert installed';
})()`;

/** Exact tool calls the agent can run to show a bordered challenge tab with a Continue button. */
export function handoffPlan(challenge: ChallengeRecord): string {
  const url = challenge.url;
  if (!url) return "No URL was found for this challenge; inspect the raw output and ask the user for the URL.";
  const message = `CRAWL GUARDIAN (${challenge.classification.title}): ${url}. Solve any visible challenge yourself, then press Continue.`;
  return [
    "Structured handoff — shows an alert banner/border and a Continue button:",
    `1. browse.navigate({ url: ${JSON.stringify(url)}, group: "crawl-guardian-handoff", keepVisible: true, keepOpen: true }) -> tab id`,
    "   Agent tabs open in the background by default; keepVisible keeps this one in front and keepOpen stops idle cleanup.",
    `2. browse.eval({ tab, expression: ${JSON.stringify(BORDER_EXPRESSION)} })`,
    `3. browse.handoff({ tab, message: ${JSON.stringify(message)}, timeoutSeconds: 600 })`,
    "   Tell the user to watch for the system notification and the orange-bordered tab with the Continue card.",
    "4. If outcome is 'continued', use browse.snapshot({ tab }) / browse.eval to capture the page and continue the task.",
  ].join("\n");
}

export function credentialInstruction(challenge: ChallengeRecord): string {
  return [
    `This was an authentication failure from \`${challenge.tool}\`, not a CAPTCHA.`,
    "Check the MCP server credential (Keychain / environment) and re-run the tool.",
    `Original arguments: ${JSON.stringify(challenge.args ?? {})}`,
    "Do not attempt to solve this manually in a browser.",
  ].join("\n");
}
