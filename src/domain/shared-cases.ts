import { amountPercent, percentText, reachPercent, wholePercent } from "./progress";

/**
 * The rules Android shares with the website, as questions and answers. The website's own
 * functions answer, shared-cases.test.ts writes the answers to shared/cases, and the Android
 * app's tests have to give the same ones (android/rules, `replay`). So a rule is decided here
 * and can't drift there.
 *
 * After changing a function or adding a question: `npm run cases`, and commit both.
 */
export interface SharedCases {
  /** The file with the function that answers. */
  from: string;
  cases: { in: unknown; out: unknown }[];
}

function ask<In, Out>(from: string, questions: readonly In[], answer: (question: In) => Out): SharedCases {
  return { from, cases: questions.map((question) => ({ in: question, out: answer(question) })) };
}

export const SHARED_CASES: Record<string, SharedCases> = {
  percent: ask("src/domain/progress.ts", [0, 0.4, 0.5, 41.2, 44.6, 99.6, 99.999, 100, 120, -3], (place) => ({
    whole: wholePercent(place),
    text: percentText(place),
    reach: reachPercent(place),
    amount: amountPercent(place),
  })),
};
