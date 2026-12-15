/**
 * Meeting times and calendar export. Meetings are stored in UTC with the organiser's IANA
 * time zone; these helpers convert a wall-clock time typed in that zone to UTC and build
 * an RFC 5545 .ics file. Pure TypeScript, no framework imports.
 */

export const DEFAULT_MEETING_MINUTES = 90;

export function isValidTimeZone(tz: string): boolean {
  try {
    new Intl.DateTimeFormat("en", { timeZone: tz });
    return true;
  } catch {
    return false;
  }
}

/** Offset of `timeZone` from UTC at `date`, in minutes (e.g. -300 for New York in winter). */
function zoneOffsetMinutes(date: Date, timeZone: string): number {
  const parts = new Intl.DateTimeFormat("en-US", {
    timeZone,
    hourCycle: "h23",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
  }).formatToParts(date);
  const get = (type: string) => Number(parts.find((p) => p.type === type)?.value);
  const asUtc = Date.UTC(get("year"), get("month") - 1, get("day"), get("hour"), get("minute"), get("second"));
  return Math.round((asUtc - date.getTime()) / 60_000);
}

/**
 * "2026-12-15T19:30" (as from <input type="datetime-local">) in `timeZone` to a UTC Date.
 * Returns null for malformed input.
 */
export function zonedLocalToUtc(local: string, timeZone: string): Date | null {
  const m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})$/.exec(local);
  if (!m || !isValidTimeZone(timeZone)) return null;
  const [, y, mo, d, h, mi] = m.map(Number);
  const naive = Date.UTC(y, mo - 1, d, h, mi);
  // Two passes settle the offset across DST changes.
  let guess = naive - zoneOffsetMinutes(new Date(naive), timeZone) * 60_000;
  guess = naive - zoneOffsetMinutes(new Date(guess), timeZone) * 60_000;
  return new Date(guess);
}

/** A UTC instant as "YYYY-MM-DDTHH:mm" wall-clock time in `timeZone`, for prefilling inputs. */
export function utcToZonedLocal(iso: string, timeZone: string): string {
  const date = new Date(iso);
  const shifted = new Date(date.getTime() + zoneOffsetMinutes(date, timeZone) * 60_000);
  return shifted.toISOString().slice(0, 16);
}

/**
 * A meeting's time for people to read. Never throws: a zone the browser doesn't know falls
 * back to UTC, and a time that isn't a real date (the database once let "infinity" in)
 * reads "Time to be confirmed", so one bad meeting can't break a page.
 */
export function formatMeetingTime(iso: string, timeZone: string, opts: { withZone?: boolean } = {}): string {
  const date = new Date(iso);
  if (!Number.isFinite(date.getTime())) return "Time to be confirmed";
  const format = (zone: string, withZone: boolean) =>
    new Intl.DateTimeFormat("en", {
      weekday: "short",
      month: "short",
      day: "numeric",
      hour: "numeric",
      minute: "2-digit",
      timeZone: zone,
      ...(withZone ? { timeZoneName: "short" as const } : {}),
    }).format(date);
  try {
    return format(timeZone, opts.withZone ?? false);
  } catch {
    return format("UTC", true);
  }
}

// ---------------------------------------------------------------------------
// iCalendar
// ---------------------------------------------------------------------------

export interface CalendarMeeting {
  id: string;
  title: string;
  startsAt: string;
  endsAt: string | null;
  location: string | null;
  videoUrl: string | null;
  notes: string | null;
  clubName: string;
  url: string | null;
  updatedAt: string;
}

function icsDate(iso: string): string {
  return new Date(iso).toISOString().replace(/[-:]/g, "").replace(/\.\d{3}/, "");
}

/** Escape TEXT values (RFC 5545 §3.3.11). */
export function icsEscape(text: string): string {
  return text.replace(/\\/g, "\\\\").replace(/;/g, "\\;").replace(/,/g, "\\,").replace(/\r?\n/g, "\\n");
}

/** Fold lines longer than 75 octets (RFC 5545 §3.1), without splitting UTF-8 characters. */
export function icsFold(line: string): string {
  const encoder = new TextEncoder();
  if (encoder.encode(line).length <= 75) return line;
  const out: string[] = [];
  let current = "";
  let limit = 75;
  for (const ch of line) {
    if (encoder.encode(current + ch).length > limit) {
      out.push(current);
      current = ch;
      limit = 74; // continuation lines start with a space
    } else {
      current += ch;
    }
  }
  out.push(current);
  return out.join("\r\n ");
}

export function buildIcs(meeting: CalendarMeeting, now: Date = new Date()): string {
  const end =
    meeting.endsAt ?? new Date(new Date(meeting.startsAt).getTime() + DEFAULT_MEETING_MINUTES * 60_000).toISOString();
  const description = [meeting.notes, meeting.videoUrl && `Join: ${meeting.videoUrl}`, meeting.url && `Details: ${meeting.url}`]
    .filter(Boolean)
    .join("\n\n");
  const lines = [
    "BEGIN:VCALENDAR",
    "VERSION:2.0",
    "PRODID:-//Aurora//Book club meetings//EN",
    "CALSCALE:GREGORIAN",
    "METHOD:PUBLISH",
    "BEGIN:VEVENT",
    `UID:meeting-${meeting.id}@aurora`,
    `DTSTAMP:${icsDate(now.toISOString())}`,
    `LAST-MODIFIED:${icsDate(meeting.updatedAt)}`,
    `DTSTART:${icsDate(meeting.startsAt)}`,
    `DTEND:${icsDate(end)}`,
    `SUMMARY:${icsEscape(`${meeting.title} (${meeting.clubName})`)}`,
    ...(meeting.location ? [`LOCATION:${icsEscape(meeting.location)}`] : []),
    ...(description ? [`DESCRIPTION:${icsEscape(description)}`] : []),
    ...(meeting.url ? [`URL:${meeting.url}`] : []),
    "BEGIN:VALARM",
    "ACTION:DISPLAY",
    `DESCRIPTION:${icsEscape(meeting.title)}`,
    "TRIGGER:-PT1H",
    "END:VALARM",
    "END:VEVENT",
    "END:VCALENDAR",
  ];
  return lines.map(icsFold).join("\r\n") + "\r\n";
}

/** Google Calendar "add event" link, for people who don't use .ics files. */
export function googleCalendarUrl(meeting: CalendarMeeting): string {
  const end =
    meeting.endsAt ?? new Date(new Date(meeting.startsAt).getTime() + DEFAULT_MEETING_MINUTES * 60_000).toISOString();
  const params = new URLSearchParams({
    action: "TEMPLATE",
    text: `${meeting.title} (${meeting.clubName})`,
    dates: `${icsDate(meeting.startsAt)}/${icsDate(end)}`,
  });
  if (meeting.location) params.set("location", meeting.location);
  const details = [meeting.notes, meeting.videoUrl, meeting.url].filter(Boolean).join("\n\n");
  if (details) params.set("details", details);
  return `https://calendar.google.com/calendar/render?${params}`;
}

export function isMeetingOver(m: { starts_at: string; ends_at: string | null }, now: number = Date.now()): boolean {
  const end = m.ends_at ? new Date(m.ends_at).getTime() : new Date(m.starts_at).getTime() + DEFAULT_MEETING_MINUTES * 60_000;
  return end < now;
}
