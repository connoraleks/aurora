import { z } from "zod";

export const usernameSchema = z
  .string()
  .trim()
  .toLowerCase()
  .regex(/^[a-z0-9_]{3,24}$/, "Use 3–24 lowercase letters, numbers or underscores.");

export const displayNameSchema = z.string().trim().min(1, "Add a name.").max(60, "Keep it under 60 characters.");
