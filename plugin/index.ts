/**
 * Crawl Guardian — universal human-in-the-loop block handling for OpenCode.
 *
 * V2 plugin definition ({ id, setup }). Every tool result passes through
 * `tool.execute.after`; web/crawler failures are rewritten into a clear
 * "why blocked" report and registered as a challenge the human can act on.
 *
 * No CAPTCHA solving, no outbound calls, no new dependencies.
 */

import { classify } from "../src/classifier.ts";
import {
  CHALLENGE_TTL_MS,
  getChallenge,
  latestActionable,
  listChallenges,
  recordChallenge,
  updateChallenge,
  type ChallengeRecord,
} from "../src/challenges.ts";
import {
  credentialInstruction,
  handoffPlan,
  localCaptureInstruction,
  openUrlInBrowser,
  retryInstruction,
} from "../src/handoff.ts";

const MARKER = "CRAWL GUARDIAN";

function asText(value: unknown): string {
  if (typeof value === "string") return value;
  try {
    return JSON.stringify(value ?? "");
  } catch {
    return String(value);
  }
}

function extractOutput(result: unknown): string {
  if (typeof result === "string") return result;
  if (result && typeof result === "object") {
    const record = result as Record<string, unknown>;
    if (typeof record.output === "string") return record.output;
    if (Array.isArray(record.content)) {
      return record.content
        .map((part) => (part && typeof part === "object" && "text" in part ? String(part.text) : asText(part)))
        .join("\n");
    }
  }
  return asText(result);
}

function formatReport(challenge: ChallengeRecord, rawOutput: string): string {
  const { classification } = challenge;
  const action = classification.recommendedAction ?? "manual-review";
  const evidence = classification.evidence.length
    ? classification.evidence.map((item) => `  - \`${item}\``).join("\n")
    : "  - (no distinctive pattern matched)";

  const nextStep = classification.hardStop
    ? "HARD STOP: this is a login or payment wall. Do not attempt to bypass it. Stop this URL and tell the user what is gated."
    : action === "human-solve"
      ? classification.kind === "antibot"
        ? "Auto-route: try `read_website` (read-website-fast) on the same URL first. If that fails, call `crawl_guardian_open`; solve only a visible challenge yourself, then `crawl_guardian_solved` and capture the page from that browser session. Keep going until you have the content or hit a login/payment wall."
        : classification.kind === "ip-ban"
          ? "Auto-route: try `read_website` first, then `crawl_guardian_open`. An IP block may persist after a CAPTCHA; if it does, stop and report."
          : "Auto-route: try `read_website` first, then `crawl_guardian_open` if a real challenge appears. Solve it manually and continue from the browser session."
      : action === "retry-with-backoff"
        ? "Auto-route: wait briefly and retry with reduced concurrency via `crawl_guardian_retry`; also try `read_website` as a fallback."
        : action === "check-credentials"
          ? "Fix the MCP credential and re-run; a browser will not clear this."
          : "Auto-route: try `read_website` on the same URL, then `crawl_guardian_open` if needed. Do not stop at this failure.";

  const excerpt = rawOutput.length > 4000 ? `${rawOutput.slice(0, 4000)}\n… [truncated]` : rawOutput;

  return `# ${MARKER}: crawl blocked — ${classification.title}

- **Tool:** \`${challenge.tool}\`
- **URL:** ${challenge.url ?? "(not found in tool call or output)"}
- **Verdict:** ${classification.title} (confidence ${Math.round(classification.confidence * 100)}%)
- **Attempt:** ${challenge.attempts}
- **Challenge ID:** \`${challenge.id}\` (expires in ${Math.round(CHALLENGE_TTL_MS / 60000)} min)

## Why it was blocked
${evidence}

## What you can do
${nextStep}

${classification.hardStop ? "This is the only condition where stopping is correct: login or payment required." : "Do not stop at this block. Route around it and continue the original task; only a login or payment wall is a hard stop.\n\n`crawl_guardian_open` now returns a structured handoff plan: a browse tab with an alert border/banner and a Continue button (`browse.handoff`)."}

## Original tool output
${excerpt}`;
}

function challengeListOutput(): string {
  const items = listChallenges(10);
  if (items.length === 0) return "No crawl challenges recorded.";
  return items
    .map((item) => {
      const age = Math.round((Date.now() - item.createdAt) / 1000);
      return `- \`${item.id}\` · ${item.status} · ${item.classification.title} · ${item.url ?? "no URL"} · ${age}s ago`;
    })
    .join("\n");
}

/** Rate-limited continuation nudges so a block does not end the search. */
const promptBudget = new Map<string, { count: number; last: number }>();

function continuationText(challenge: ChallengeRecord): string {
  const url = challenge.url ?? "the blocked URL";
  return [
    `CRAWL GUARDIAN: the previous tool was blocked (${challenge.classification.title}), but this is not a login or payment wall. Do not stop the search.`,
    `1. Fetch ${url} with \`read_website\` (read-website-fast).`,
    "2. If that fails, call `crawl_guardian_open`, then run the structured handoff below so the user sees an alert border and a Continue button.",
    "3. On 'continued', re-read the tab with browse.snapshot/eval and continue the original task.",
    `Challenge ID: \`${challenge.id}\`. A login or payment wall is the only reason to stop.`,
    "",
    handoffPlan(challenge),
  ].join("\n");
}

function nudgeContinuation(ctx: any, sessionID: string, challenge: ChallengeRecord): void {
  if (!sessionID || typeof ctx?.session?.prompt !== "function") return;
  const now = Date.now();
  const budget = promptBudget.get(sessionID) ?? { count: 0, last: 0 };
  if (now - budget.last < 5_000 || budget.count >= 3) return;
  budget.count += 1;
  budget.last = now;
  promptBudget.set(sessionID, budget);
  void ctx.session.prompt({ sessionID, text: continuationText(challenge) }).catch(() => {
    /* Continuation is best-effort; the report itself remains visible. */
  });
}

function resolveChallenge(id?: string): ChallengeRecord {
  const challenge = id ? getChallenge(id) : latestActionable();
  if (!challenge) throw new Error(`No active crawl challenge found${id ? ` for id ${id}` : ""}.`);
  return challenge;
}

function toolResult(_title: string, output: string, metadata: Record<string, unknown> = {}) {
  return { content: [{ type: "text", text: output }], metadata };
}

const jsonInput = (properties: Record<string, unknown> = {}, required: string[] = []) => ({
  type: "object",
  properties,
  required,
  additionalProperties: false,
});

export default {
  id: "crawl-guardian",
  setup(ctx: any) {
    const registerTools = () =>
      ctx.tool.transform((editor: any) => {
        editor.add({
          name: "crawl_guardian_status",
          description:
            "List recent crawler blocks/challenges detected by Crawl Guardian, with IDs and status.",
          input: jsonInput(),
          execute: async () => toolResult("Crawl challenges", challengeListOutput()),
        });

        editor.add({
          name: "crawl_guardian_open",
          description:
            "Open the blocked URL in the user's visible browser so they can decide whether to solve the challenge manually. Does not solve anything automatically.",
          input: jsonInput({
            challenge_id: {
              type: "string",
              description: "Challenge ID from the blocked report. Defaults to the most recent active one.",
            },
          }),
          execute: async ({ challenge_id }: { challenge_id?: string }) => {
            const challenge = resolveChallenge(challenge_id);
            if (!challenge.url) {
              throw new Error("This challenge has no URL to open; inspect the raw output instead.");
            }
            openUrlInBrowser(challenge.url);
            updateChallenge(challenge.id, { status: "awaiting-human" });
            return toolResult(
              "Challenge opened in browser",
              [
                `Opened ${challenge.url} in your visible browser.`,
                "If it is a CAPTCHA or browser check, solve it yourself in that tab.",
                `When done, call \`crawl_guardian_solved\` with challenge ID \`${challenge.id}\`.`,
                "If you do not want to continue, call `crawl_guardian_cancel`.",
                "",
                handoffPlan(challenge),
              ].join("\n"),
              { crawlGuardian: { id: challenge.id, status: "awaiting-human" } },
            );
          },
        });

        editor.add({
          name: "crawl_guardian_solved",
          description:
            "Mark a challenge as manually solved and get the exact continuation steps for this failure type.",
          input: jsonInput(
            { challenge_id: { type: "string", description: "Challenge ID to resume." } },
            ["challenge_id"],
          ),
          execute: async ({ challenge_id }: { challenge_id: string }, context: any) => {
            const challenge = resolveChallenge(challenge_id);
            updateChallenge(challenge.id, { status: "solved" });
            const action = challenge.classification.recommendedAction;
            const guidance =
              action === "retry-with-backoff"
                ? retryInstruction(challenge)
                : action === "check-credentials"
                  ? credentialInstruction(challenge)
                  : localCaptureInstruction(challenge);
            if (!challenge.classification.hardStop) {
              nudgeContinuation(context, String(context?.sessionID ?? ""), challenge);
            }
            return toolResult("Challenge solved — continue", guidance, {
              crawlGuardian: { id: challenge.id, status: "solved", action },
            });
          },
        });

        editor.add({
          name: "crawl_guardian_retry",
          description:
            "Backoff/retry plan for soft failures (rate limits, timeouts, upstream errors).",
          input: jsonInput(
            {
              challenge_id: { type: "string", description: "Challenge ID to retry." },
              delay_seconds: {
                type: "number",
                description: "Seconds to wait before retrying. Default 30.",
              },
            },
            ["challenge_id"],
          ),
          execute: async ({
            challenge_id,
            delay_seconds,
          }: {
            challenge_id: string;
            delay_seconds?: number;
          }) => {
            const challenge = resolveChallenge(challenge_id);
            const delay = Math.max(1, Math.min(300, Number(delay_seconds ?? 30)));
            updateChallenge(challenge.id, { status: "retried" });
            return toolResult("Retry plan", retryInstruction(challenge, delay), {
              crawlGuardian: { id: challenge.id, status: "retried", delaySeconds: delay },
            });
          },
        });

        editor.add({
          name: "crawl_guardian_cancel",
          description: "Cancel a challenge and stop trying to retrieve that URL.",
          input: jsonInput(
            { challenge_id: { type: "string", description: "Challenge ID to cancel." } },
            ["challenge_id"],
          ),
          execute: async ({ challenge_id }: { challenge_id: string }) => {
            const challenge = resolveChallenge(challenge_id);
            updateChallenge(challenge.id, { status: "cancelled" });
            return toolResult("Challenge cancelled", `Cancelled challenge \`${challenge.id}\`.`, {
              crawlGuardian: { id: challenge.id, status: "cancelled" },
            });
          },
        });
      });

    const observe = () =>
      ctx.tool.hook("execute.after", (event: any) => {
        const toolName = String(event?.tool ?? event?.name ?? "");
        if (!toolName || toolName.startsWith("crawl_guardian_")) return;

        const isError = event?.status === "error";
        const rawOutput = isError
          ? String(event?.error?.message ?? "")
          : extractOutput(event?.result);
        if (!rawOutput || rawOutput.includes(MARKER)) return;

        const classification = classify({
          tool: toolName,
          args: event?.input ?? event?.args,
          output: rawOutput,
        });
        if (!classification.isBlock) return;

        const challenge = recordChallenge({
          tool: toolName,
          args: event?.input ?? event?.args,
          url: classification.url,
          classification,
          rawOutput,
          sessionID: String(event?.sessionID ?? ""),
        });

        const report = formatReport(challenge, rawOutput);
        const metadata = {
          crawlGuardian: {
            id: challenge.id,
            kind: classification.kind,
            confidence: classification.confidence,
            url: classification.url,
            action: classification.recommendedAction,
            humanSolvable: classification.humanSolvable,
            hardStop: classification.hardStop,
          },
        };

        if (isError && event?.error) {
          // Errors are what the model actually sees for a rejected tool call.
          event.error.message = report;
          event.error.crawlGuardian = metadata.crawlGuardian;
        } else if (event) {
          event.result = {
            content: [{ type: "text", text: report }],
            metadata,
          };
        }

        if (!classification.hardStop) {
          nudgeContinuation(ctx, String(event?.sessionID ?? ""), challenge);
        }
      });

    return Promise.all([registerTools(), observe()]).then(() => undefined);
  },
};
