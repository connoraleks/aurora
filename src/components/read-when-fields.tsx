"use client";

import { MONTHS, PAST_WORDS, pastMonths, pastYears, type ReadWhen } from "@/domain/club-past-books";

const select = "h-11 min-w-0 rounded-xl border border-field-edge bg-surface-sunken px-3 text-[15px] text-ink transition-colors focus:border-focus sm:h-10";

/** The year a club read a book, then the month for someone who remembers it. `title` tells several apart for a screen reader. */
export function ReadWhenFields({ title, when, today, onChange }: { title: string; when: ReadWhen; today: string; onChange: (when: ReadWhen) => void }) {
  return (
    <span className="grid max-w-80 grid-cols-2 gap-2">
      <select
        aria-label={`${PAST_WORDS.year}, ${title}`}
        value={when.year ?? ""}
        onChange={(e) => {
          const year = Number(e.target.value) || null;
          onChange({ year, month: year && when.month && pastMonths(year, today).includes(when.month) ? when.month : null });
        }}
        className={select}
      >
        <option value="">{PAST_WORDS.noYear}</option>
        {pastYears(today).map((year) => (
          <option key={year} value={year}>
            {year}
          </option>
        ))}
      </select>
      {when.year && (
        <select
          aria-label={`${PAST_WORDS.month}, ${title}`}
          value={when.month ?? ""}
          onChange={(e) => onChange({ ...when, month: Number(e.target.value) || null })}
          className={`${select} animate-settle-in`}
        >
          <option value="">{PAST_WORDS.noMonth}</option>
          {pastMonths(when.year, today).map((month) => (
            <option key={month} value={month}>
              {MONTHS[month - 1]}
            </option>
          ))}
        </select>
      )}
    </span>
  );
}
