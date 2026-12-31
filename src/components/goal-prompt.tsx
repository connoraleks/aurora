"use client";

import { useState, useTransition } from "react";
import { closeGoalPromptAction } from "@/app/(app)/home/actions";
import { GoalForm } from "@/components/reading-goal";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { CardCloseButton } from "@/components/ui/card-close";
import { goalPromptText } from "@/domain/stats";

/**
 * Home's "Set your 2027 reading goal" card, in December and January (goalPromptYear says when).
 * It goes once the year has a goal, or when it's closed, which puts it away on every device. The
 * iPhone app has the same card (GoalPromptCard).
 */
export function GoalPrompt({ year, startsLater }: { year: number; startsLater: boolean }) {
  const [hidden, setHidden] = useState(false);
  const [, startTransition] = useTransition();
  if (hidden) return null;

  function close() {
    setHidden(true);
    startTransition(() => void closeGoalPromptAction(year));
  }

  return (
    <Card>
      <CardHeader>
        <CardTitle>Set your {year} reading goal</CardTitle>
        <CardCloseButton label="Hide reading goal card" onClick={close} />
      </CardHeader>
      <CardBody className="flex flex-col gap-4 pt-2">
        <p className="text-ink-muted">{goalPromptText(startsLater)}</p>
        <GoalForm year={year} current={null} />
      </CardBody>
    </Card>
  );
}
