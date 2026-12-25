import "server-only";

import type { SupabaseClient } from "@supabase/supabase-js";
import { ImageResponse } from "next/og";
import { BOOKPLATE_PAPER, parseBookplate, type Bookplate } from "@/domain/bookplate";
import {
  BOOKPLATE_PICTURE_SCALE,
  PICTURE_FILE_SIZE,
  PICTURE_PAINTS,
  bookplatePictureFile,
  pictureKind,
  pictureLayers,
  readyPictureFile,
  type ReadyPicture,
} from "@/domain/profile-picture";
import { CardBookplate, cardFonts } from "@/lib/card-art";
import { publicEnv } from "@/lib/env";

/**
 * Saving your picture (src/domain/profile-picture.ts). A drawing or a bookplate is turned into
 * an image here and kept in avatars/<your id>/ like an uploaded photo; the iPhone app draws the
 * same image itself (ios/Aurora/Design/ProfilePictureView.swift).
 */

/** The full square; every screen crops it to a circle. */
export async function renderReadyPicture(pick: ReadyPicture): Promise<ArrayBuffer> {
  const size = PICTURE_FILE_SIZE;
  return new ImageResponse(
    (
      <svg width={size} height={size} viewBox="0 0 100 100">
        <rect width={100} height={100} fill={PICTURE_PAINTS[pick.color].back} />
        {pictureLayers(pick).map((layer, i) => (
          <path key={i} {...layer} strokeLinecap="round" strokeLinejoin="round" />
        ))}
      </svg>
    ),
    { width: size, height: size },
  ).arrayBuffer();
}

/** On its own paper, with the small layout: people mostly see it a thumbnail across. */
export async function renderBookplatePicture(plate: Bookplate): Promise<ArrayBuffer> {
  const size = PICTURE_FILE_SIZE;
  return new ImageResponse(
    (
      <div style={{ display: "flex", width: "100%", height: "100%", alignItems: "center", justifyContent: "center", backgroundColor: BOOKPLATE_PAPER, fontFamily: "Fraunces" }}>
        <CardBookplate plate={plate} size={Math.round(size * BOOKPLATE_PICTURE_SCALE[plate.frame])} small />
      </div>
    ),
    { width: size, height: size, fonts: await cardFonts() },
  ).arrayBuffer();
}

const folder = (userId: string) => `${publicEnv().NEXT_PUBLIC_SUPABASE_URL}/storage/v1/object/public/avatars/${userId}/`;

/**
 * Point the profile at a picture already in avatars/<user id>/, or at none (null), and remove
 * the older ones so only the current one is kept. False when it couldn't be saved.
 */
export async function setPicture(supabase: SupabaseClient, userId: string, url: string | null): Promise<boolean> {
  const prefix = folder(userId);
  if (url && !url.startsWith(prefix)) return false;
  const { error } = await supabase.from("profiles").update({ avatar_url: url }).eq("id", userId);
  if (error) return false;
  const keep = url ? url.slice(prefix.length) : null;
  const { data: files } = await supabase.storage.from("avatars").list(userId);
  const stale = (files ?? []).filter((f) => f.name !== keep).map((f) => `${userId}/${f.name}`);
  if (stale.length) await supabase.storage.from("avatars").remove(stale);
  return true;
}

async function storePicture(supabase: SupabaseClient, userId: string, file: string, image: ArrayBuffer): Promise<string | null> {
  const { error } = await supabase.storage.from("avatars").upload(`${userId}/${file}`, image, { contentType: "image/png" });
  if (error) return null;
  const url = folder(userId) + file;
  return (await setPicture(supabase, userId, url)) ? url : null;
}

/** Make a ready-made drawing your picture. Its address, or null when it couldn't be saved. */
export async function chooseReadyPicture(supabase: SupabaseClient, userId: string, pick: ReadyPicture): Promise<string | null> {
  return storePicture(supabase, userId, readyPictureFile(pick, Date.now()), await renderReadyPicture(pick));
}

/** Make your bookplate your picture. */
export async function chooseBookplatePicture(supabase: SupabaseClient, userId: string, plate: Bookplate): Promise<string | null> {
  return storePicture(supabase, userId, bookplatePictureFile(Date.now()), await renderBookplatePicture(plate));
}

/**
 * After the bookplate was edited: when it is also your picture, draw the picture again, or go
 * back to initials if the bookplate was taken off.
 */
export async function refreshBookplatePicture(supabase: SupabaseClient, userId: string): Promise<void> {
  const { data } = await supabase.from("profiles").select("avatar_url, bookplate").eq("id", userId).maybeSingle();
  if (pictureKind(data?.avatar_url).kind !== "bookplate") return;
  const plate = parseBookplate(data?.bookplate);
  if (plate) await chooseBookplatePicture(supabase, userId, plate);
  else await setPicture(supabase, userId, null);
}
