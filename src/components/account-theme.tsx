"use client";

import { saveSettingsAction } from "@/app/(app)/settings/actions";
import { ThemeCycleButton } from "@/components/theme-toggle";

/** The header's theme button, saving each change to the account. */
export function AccountThemeButton() {
  return <ThemeCycleButton onChange={(theme) => void saveSettingsAction({ theme })} />;
}
