/**
 * What starting a club's Up next book asks while another one is being read: a club reads one at a
 * time, so the other one ends for everyone. The iPhone's is ClubBooks.swift: same words.
 */
export function startBookQuestion(next: string, current: string): { question: string; detail: string } {
  return { question: `Start ${next} now?`, detail: `${current} ends for everyone and moves to the club's finished books.` };
}
