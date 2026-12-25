"use client";

import { useEffect, useRef, useState, useTransition } from "react";
import { Alert } from "@/components/ui/alert";
import { Avatar } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { Field, Input, Textarea } from "@/components/ui/field";
import { parseGenres, SUGGESTED_GENRES } from "@/domain/settings";
import { cn } from "@/lib/cn";
import type { Profile } from "@/lib/data";
import { browserClient } from "@/lib/supabase/lazy-client";
import { saveAvatarAction, saveProfileAction, type FormState } from "./actions";

/** Square-crops and shrinks a photo to 512px JPEG in the browser before upload. */
async function shrinkPhoto(file: File): Promise<Blob> {
  const bitmap = await createImageBitmap(file);
  const side = Math.min(bitmap.width, bitmap.height);
  const size = Math.min(512, side);
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = size;
  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error("no canvas");
  ctx.drawImage(bitmap, (bitmap.width - side) / 2, (bitmap.height - side) / 2, side, side, 0, 0, size, size);
  return new Promise((resolve, reject) => canvas.toBlob((b) => (b ? resolve(b) : reject(new Error("encode"))), "image/jpeg", 0.86));
}

function AvatarPicker({ profile, userId }: { profile: Profile; userId: string }) {
  const [url, setUrl] = useState(profile.avatar_url);
  const [error, setError] = useState<string | null>(null);
  const [pending, startTransition] = useTransition();
  const input = useRef<HTMLInputElement>(null);

  function save(next: string) {
    startTransition(async () => {
      const result = await saveAvatarAction(next);
      if (result.error) setError(result.error);
      else setUrl(next || null);
    });
  }

  async function upload(file: File) {
    setError(null);
    try {
      const photo = await shrinkPhoto(file);
      const supabase = await browserClient();
      const path = `${userId}/${Date.now()}.jpg`;
      const { error: uploadError } = await supabase.storage.from("avatars").upload(path, photo, { contentType: "image/jpeg" });
      if (uploadError) throw uploadError;
      save(supabase.storage.from("avatars").getPublicUrl(path).data.publicUrl);
    } catch {
      setError("Couldn't upload that photo. Try a JPEG or PNG.");
    }
  }

  return (
    <div className="flex items-center gap-4">
      <Avatar name={profile.display_name} src={url} size="lg" outlined />
      <div className="flex flex-col gap-1.5">
        <div className="flex flex-wrap gap-2">
          <Button type="button" size="sm" variant="secondary" disabled={pending} onClick={() => input.current?.click()}>
            {pending ? "Saving…" : url ? "Change photo" : "Add a photo"}
          </Button>
          {url && (
            <Button type="button" size="sm" variant="ghost" disabled={pending} onClick={() => save("")}>
              Remove
            </Button>
          )}
        </div>
        {error && <p className="text-sm text-danger">{error}</p>}
        <input
          ref={input}
          type="file"
          accept="image/jpeg,image/png,image/webp,image/heic"
          className="hidden"
          onChange={(e) => {
            const file = e.target.files?.[0];
            if (file) void upload(file);
            e.target.value = "";
          }}
        />
      </div>
    </div>
  );
}

function GenrePicker({ initial, onChange }: { initial: string[]; onChange: () => void }) {
  const [genres, setGenresState] = useState(initial);
  const setGenres = (next: string[]) => {
    setGenresState(next);
    onChange();
  };
  const [draft, setDraft] = useState("");
  const has = (g: string) => genres.some((x) => x.toLowerCase() === g.toLowerCase());
  const toggle = (g: string) => setGenres(has(g) ? genres.filter((x) => x.toLowerCase() !== g.toLowerCase()) : parseGenres([...genres, g]));
  const extra = genres.filter((g) => !SUGGESTED_GENRES.some((s) => s.toLowerCase() === g.toLowerCase()));

  return (
    <div className="flex flex-col gap-2">
      <input type="hidden" name="favorite_genres" value={genres.join(",")} />
      <div className="flex flex-wrap gap-2">
        {[...SUGGESTED_GENRES, ...extra].map((g) => (
          <button
            key={g}
            type="button"
            aria-pressed={has(g)}
            onClick={() => toggle(g)}
            className={cn(
              "rounded-full border px-3 py-1 text-sm transition-colors",
              has(g) ? "border-transparent bg-primary text-primary-ink" : "border-line text-ink-muted hover:text-ink",
            )}
          >
            {g}
          </button>
        ))}
      </div>
      <div className="flex gap-2">
        <Input
          value={draft}
          onChange={(e) => setDraft(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === "Enter") {
              e.preventDefault();
              if (draft.trim()) setGenres(parseGenres([...genres, draft]));
              setDraft("");
            }
          }}
          placeholder="Add your own (cozy fantasy, manga…)"
          maxLength={32}
          aria-label="Add a genre"
        />
        <Button
          type="button"
          variant="secondary"
          onClick={() => {
            if (draft.trim()) setGenres(parseGenres([...genres, draft]));
            setDraft("");
          }}
        >
          Add
        </Button>
      </div>
    </div>
  );
}

/** What the form would send, as one string, to tell a real change from a field that was only visited. */
function snapshot(data: FormData) {
  return JSON.stringify(["display_name", "bio", "favorite_genres"].map((k) => String(data.get(k) ?? "").trim()));
}

/**
 * Your name, bio and genres save a moment after you stop typing, like the rest of Settings and
 * like the iPhone app. A new username waits for its own Save button, because a half-typed
 * username shouldn't go live (it is your profile's address). While one is waiting, nothing
 * else is sent, so the old username isn't saved back over it.
 */
export function ProfileForm({ profile, userId }: { profile: Profile; userId: string }) {
  const [state, setState] = useState<FormState>({});
  const [pending, startTransition] = useTransition();
  const [savedUsername, setSavedUsername] = useState(profile.username);
  const [username, setUsername] = useState(profile.username);
  const form = useRef<HTMLFormElement>(null);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const lastSaved = useRef<string | null>(null);
  const usernameChanged = username.trim().toLowerCase() !== savedUsername;

  function send(withUsername: boolean) {
    if (timer.current) clearTimeout(timer.current);
    timer.current = null;
    const el = form.current;
    if (!el) return;
    const data = new FormData(el);
    if (!withUsername) {
      if (usernameChanged) return;
      // A name is required, so an emptied box waits for one instead of showing an error mid-edit.
      if (!String(data.get("display_name") ?? "").trim()) return;
      if (snapshot(data) === lastSaved.current) return;
    }
    const sent = snapshot(data);
    const sentUsername = String(data.get("username") ?? "").trim().toLowerCase();
    startTransition(async () => {
      const result = await saveProfileAction({}, data);
      if (result.ok) {
        lastSaved.current = sent;
        setSavedUsername(sentUsername);
      }
      setState(result);
    });
  }
  const saveSoon = () => {
    if (timer.current) clearTimeout(timer.current);
    timer.current = setTimeout(() => send(false), 800);
  };

  // What's on the page as it loads is what's saved; leaving the page drops a pending timer.
  useEffect(() => {
    if (form.current) lastSaved.current = snapshot(new FormData(form.current));
    return () => {
      if (timer.current) clearTimeout(timer.current);
    };
  }, []);

  const failed = !!state.error || !!state.fieldErrors;
  return (
    <div className="flex flex-col gap-6">
      <AvatarPicker profile={profile} userId={userId} />
      <form
        ref={form}
        onChange={saveSoon}
        onBlur={() => send(false)}
        onSubmit={(e) => {
          e.preventDefault();
          send(true);
        }}
        className="flex flex-col gap-5"
      >
        {state.error && <Alert tone="danger">{state.error}</Alert>}
        <div className="grid grid-cols-1 gap-5 sm:grid-cols-2">
          <Field label="Name" error={state.fieldErrors?.display_name}>
            {(props) => <Input {...props} name="display_name" defaultValue={profile.display_name} maxLength={60} required autoComplete="name" />}
          </Field>
          <Field label="Username" error={state.fieldErrors?.username}>
            {(props) => (
              <div className="flex items-center rounded-xl border border-field-edge bg-surface-sunken focus-within:border-focus">
                <span className="pl-3 text-ink-faint">@</span>
                <Input
                  {...props}
                  name="username"
                  value={username}
                  onChange={(e) => setUsername(e.target.value)}
                  maxLength={24}
                  required
                  autoCapitalize="none"
                  spellCheck={false}
                  className="border-0 bg-transparent shadow-none"
                />
              </div>
            )}
          </Field>
        </div>
        <Field label="Bio" error={state.fieldErrors?.bio}>
          {(props) => <Textarea {...props} name="bio" defaultValue={profile.bio ?? ""} maxLength={500} placeholder="What do you like to read?" />}
        </Field>
        <div className="flex flex-col gap-1.5">
          <span className="text-sm font-medium text-ink">Favorite genres</span>
          <GenrePicker initial={profile.favorite_genres ?? []} onChange={saveSoon} />
        </div>
        <div className="flex min-h-10 flex-wrap items-center gap-3">
          {(usernameChanged || failed) && (
            <Button type="submit" disabled={pending}>
              {pending ? "Saving…" : usernameChanged ? "Save username" : "Try again"}
            </Button>
          )}
          <p aria-live="polite" className="text-sm text-ink-faint">
            {usernameChanged
              ? "A new username is saved when you press Save, so a half-typed one never goes live."
              : pending
                ? "Saving…"
                : state.ok
                  ? "Saved"
                  : failed
                    ? ""
                    : "Changes save by themselves."}
          </p>
        </div>
      </form>
    </div>
  );
}
