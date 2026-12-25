"use client";

import { useEffect } from "react";
import { MAKE_IT_YOURS_COOKIE } from "@/domain/make-it-yours";

/** Remembers in this browser that `me` (an account id) has had the walkthrough. */
export function rememberMakeItYours(me: string) {
  document.cookie = `${MAKE_IT_YOURS_COOKIE}=${me}; path=/; max-age=${60 * 60 * 24 * 400}; samesite=lax`;
}

/** The account says you've had it, maybe on another device: from here on this browser knows too. */
export function MakeItYoursSeen({ me }: { me: string }) {
  useEffect(() => rememberMakeItYours(me), [me]);
  return null;
}
