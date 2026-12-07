import type { Classification } from "./classifier.ts";

export type ChallengeStatus =
  | "detected"
  | "awaiting-human"
  | "solved"
  | "cancelled"
  | "retried"
  | "expired";

export interface ChallengeRecord {
  id: string;
  tool: string;
  args: unknown;
  url: string | null;
  classification: Classification;
  rawOutput: string;
  sessionID: string;
  createdAt: number;
  attempts: number;
  status: ChallengeStatus;
}

/** Deliberately in-memory: challenge text can contain sensitive URLs and cookies. */
const challenges = new Map<string, ChallengeRecord>();

export const CHALLENGE_TTL_MS = 10 * 60 * 1000;
const DEDUPE_WINDOW_MS = 5 * 60 * 1000;

export function pruneExpired(now = Date.now()): void {
  for (const challenge of challenges.values()) {
    if (
      challenge.status !== "expired" &&
      now - challenge.createdAt > CHALLENGE_TTL_MS
    ) {
      challenge.status = "expired";
    }
  }
}

export function recordChallenge(input: {
  tool: string;
  args: unknown;
  url: string | null;
  classification: Classification;
  rawOutput: string;
  sessionID: string;
}): ChallengeRecord {
  const now = Date.now();
  pruneExpired(now);

  for (const challenge of challenges.values()) {
    if (
      challenge.tool === input.tool &&
      challenge.url === input.url &&
      now - challenge.createdAt < DEDUPE_WINDOW_MS &&
      challenge.status !== "cancelled" &&
      challenge.status !== "expired"
    ) {
      challenge.attempts += 1;
      challenge.classification = input.classification;
      challenge.rawOutput = input.rawOutput;
      challenge.createdAt = now;
      challenge.status = "detected";
      return challenge;
    }
  }

  const challenge: ChallengeRecord = {
    id: `chg_${now.toString(36)}_${Math.random().toString(36).slice(2, 8)}`,
    tool: input.tool,
    args: input.args,
    url: input.url,
    classification: input.classification,
    rawOutput: input.rawOutput,
    sessionID: input.sessionID,
    createdAt: now,
    attempts: 1,
    status: "detected",
  };
  challenges.set(challenge.id, challenge);
  return challenge;
}

export function getChallenge(id: string): ChallengeRecord | undefined {
  pruneExpired();
  return challenges.get(id);
}

export function listChallenges(limit = 10): ChallengeRecord[] {
  pruneExpired();
  return [...challenges.values()]
    .sort((a, b) => b.createdAt - a.createdAt)
    .slice(0, limit);
}

export function latestActionable(): ChallengeRecord | undefined {
  return listChallenges(20).find(
    (challenge) =>
      challenge.status !== "cancelled" &&
      challenge.status !== "expired" &&
      challenge.status !== "retried",
  );
}

export function updateChallenge(
  id: string,
  patch: Partial<Pick<ChallengeRecord, "status" | "classification" | "rawOutput">>,
): ChallengeRecord | undefined {
  const challenge = getChallenge(id);
  if (!challenge) return undefined;
  Object.assign(challenge, patch);
  return challenge;
}
