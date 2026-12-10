/**
 * A disc of colour as it looks through a heavy blur (~140px on a 40rem disc), drawn as a gradient
 * so it costs nothing to paint. Stops follow the blurred edge's falloff. Use on a box scaled 1.8×.
 */
export const SOFT_GLOW = (color: string) =>
  `radial-gradient(closest-side, ${color}, color-mix(in srgb, ${color} 80%, transparent) 37%, color-mix(in srgb, ${color} 42%, transparent) 60%, color-mix(in srgb, ${color} 10%, transparent) 83%, transparent)`;
