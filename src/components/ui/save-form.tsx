"use client";

import { unstable_rethrow } from "next/navigation";
import type { ComponentProps } from "react";
import { showNote } from "./note";

/**
 * How a one-press save went, as its server action says: what went wrong, what to say when it
 * worked (nothing, when the page already shows it), and what to hand back to take it back.
 */
export interface Saved<U = never> {
  error?: string;
  note?: string;
  undo?: U;
}

export const UNSENT = "That didn't save. Check your connection and try again.";

/**
 * Runs a save that has no form of its own to answer in, and says so at the foot of the window
 * (note.tsx): when it failed, when the network did, and with Undo when it can be taken back.
 * True when it worked.
 */
export async function save<U>(work: () => Promise<Saved<U>>, undo?: (what: U) => Promise<Saved<unknown>>): Promise<boolean> {
  let result: Saved<U>;
  try {
    result = await work();
  } catch (error) {
    // An action that ends on another page says so by throwing.
    unstable_rethrow(error);
    showNote({ text: UNSENT, problem: true });
    return false;
  }
  if (result.error) {
    showNote({ text: result.error, problem: true });
    return false;
  }
  const what = result.undo;
  if (result.note) {
    showNote({ text: result.note, act: undo && what !== undefined ? { label: "Undo", run: () => save(() => undo(what)) } : undefined });
  }
  return true;
}

/** A form that is one press (a status, a switch, a shelf): never silent when it didn't save. */
export function SaveForm<U>({
  action,
  undo,
  ...form
}: Omit<ComponentProps<"form">, "action"> & {
  action: (form: FormData) => Promise<Saved<U>>;
  undo?: (what: U) => Promise<Saved<unknown>>;
}) {
  return <form {...form} action={async (data) => void (await save(() => action(data), undo))} />;
}
