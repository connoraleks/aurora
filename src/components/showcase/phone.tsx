import type { ReactNode } from "react";
import Image from "next/image";
import { cn } from "@/lib/cn";

/**
 * A drawn iPhone for the signed-out showcase. Everything inside is concept art built from the
 * app's own tokens and components, so it restyles with the theme and never goes stale as a
 * screenshot would. The screen is hidden from assistive tech; `label` describes it instead.
 */
export function Phone({
  label,
  children,
  className,
  screenClassName,
  time = "9:41",
}: {
  label: string;
  children: ReactNode;
  className?: string;
  screenClassName?: string;
  time?: string;
}) {
  return (
    <div
      role="img"
      aria-label={label}
      className={cn(
        "relative w-[16.5rem] shrink-0 rounded-[2.75rem] border border-line-strong bg-surface-raised p-2 shadow-md sm:w-[18rem]",
        className,
      )}
    >
      <div
        aria-hidden
        className={cn("relative flex aspect-[9/19.5] flex-col overflow-hidden rounded-[2.25rem] bg-bg text-left", screenClassName)}
      >
        <div className="relative z-10 flex items-center justify-between px-6 pt-3 pb-1 text-[11px] font-semibold text-ink">
          <span>{time}</span>
          <span className="absolute top-2.5 left-1/2 h-5 w-[4.5rem] -translate-x-1/2 rounded-full bg-primary-ink ring-1 ring-line" />
          <span className="flex items-center gap-1">
            <span className="flex items-end gap-[2px]">
              {[4, 6, 8, 10].map((h) => (
                <span key={h} className="w-[3px] rounded-sm bg-ink" style={{ height: h }} />
              ))}
            </span>
            <span className="ml-1 h-[9px] w-[18px] rounded-[3px] border border-ink-muted p-[1px]">
              <span className="block h-full w-3/4 rounded-[1px] bg-ink" />
            </span>
          </span>
        </div>
        {children}
      </div>
    </div>
  );
}

/**
 * A real capture of the iPhone app (iPhone 17 Pro simulator, made-up showcase data; see
 * ios/Aurora/Debug/ShowcaseHarness.swift) in a phone frame. With `video`, it plays a short muted
 * loop, and the still stands in when the reader prefers reduced motion.
 */
export function AppShot({
  name,
  alt,
  video = false,
  priority = false,
  className,
}: {
  /** File stem in public/showcase, e.g. "iphone-home-night". */
  name: string;
  alt: string;
  /** Play public/showcase/<clip>.mp4 over the still. */
  video?: string | false;
  priority?: boolean;
  className?: string;
}) {
  const still = `/showcase/${name}.png`;
  return (
    <figure
      className={cn(
        "relative w-[16.5rem] shrink-0 rounded-[2.75rem] border border-line-strong bg-surface-raised p-2 shadow-md sm:w-[18rem]",
        className,
      )}
    >
      <div className="relative aspect-[402/874] overflow-hidden rounded-[2.25rem] bg-bg">
        {video ? (
          <>
            <video
              src={`/showcase/${video}.mp4`}
              poster={still}
              autoPlay
              muted
              loop
              playsInline
              preload="metadata"
              aria-label={alt}
              className="absolute inset-0 size-full object-cover motion-reduce:hidden"
            />
            <Image src={still} alt={alt} fill sizes="18rem" className="hidden object-cover motion-reduce:block" />
          </>
        ) : (
          <Image src={still} alt={alt} fill sizes="(min-width: 640px) 18rem, 16.5rem" priority={priority} className="object-cover" />
        )}
        {/* Dynamic Island: the simulator capture leaves its spot empty. */}
        <span aria-hidden className="absolute top-[1.3%] left-1/2 h-[4%] w-[31%] -translate-x-1/2 rounded-full bg-black" />
      </div>
    </figure>
  );
}

/**
 * A real capture from a bigger screen (iPad, or the iPhone Duo folded or open) in a plain
 * rounded frame. `width`/`height` are the image's pixel size, so the frame keeps its shape.
 */
export function DeviceShot({
  src,
  alt,
  width,
  height,
  className,
  sizes,
}: {
  /** Path under public, e.g. "/showcase/ipad-home-night.jpg". */
  src: string;
  alt: string;
  width: number;
  height: number;
  className?: string;
  sizes: string;
}) {
  return (
    <figure
      className={cn("relative shrink-0 rounded-[2rem] border border-line-strong bg-surface-raised p-2 shadow-md", className)}
    >
      <div className="relative overflow-hidden rounded-[1.5rem] bg-bg" style={{ aspectRatio: `${width} / ${height}` }}>
        <Image src={src} alt={alt} fill sizes={sizes} className="object-cover" />
      </div>
    </figure>
  );
}
