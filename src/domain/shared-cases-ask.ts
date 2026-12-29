/** One rule's questions and the website's answers (shared-cases.ts). */
export interface SharedCases {
  /** The file with the function that answers. */
  from: string;
  cases: { in: unknown; out: unknown }[];
}

export function ask<In, Out>(from: string, questions: readonly In[], answer: (question: In) => Out): SharedCases {
  return { from, cases: questions.map((question) => ({ in: question, out: answer(question) })) };
}
