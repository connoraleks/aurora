import { rowText } from "@/domain/player-screenshot";

/**
 * Text from a screenshot, in the browser. Nothing is uploaded: tesseract.js runs as
 * WebAssembly on the reader's device (its engine and English model download once from a CDN).
 * Player screens are usually light text on a dark cover-coloured background, which OCR reads
 * poorly, so the image is turned grey, flipped to dark-on-light when needed and stretched for
 * contrast first. One line per row, with tabs between things that stand apart (`rowText`).
 */
export async function recognizeScreenshot(file: Blob): Promise<string> {
  const bitmap = await createImageBitmap(file);
  const scale = Math.min(1, 2000 / Math.max(bitmap.width, bitmap.height));
  const canvas = document.createElement("canvas");
  canvas.width = Math.round(bitmap.width * scale);
  canvas.height = Math.round(bitmap.height * scale);
  const ctx = canvas.getContext("2d", { willReadFrequently: true });
  if (!ctx) throw new Error("This browser can't read images.");
  ctx.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
  bitmap.close();

  const image = ctx.getImageData(0, 0, canvas.width, canvas.height);
  const px = image.data;
  let sum = 0;
  for (let i = 0; i < px.length; i += 4) {
    const grey = 0.299 * px[i] + 0.587 * px[i + 1] + 0.114 * px[i + 2];
    px[i] = grey;
    sum += grey;
  }
  const invert = sum / (px.length / 4) < 128;
  for (let i = 0; i < px.length; i += 4) {
    let v = invert ? 255 - px[i] : px[i];
    v = Math.max(0, Math.min(255, (v - 128) * 1.6 + 128));
    px[i] = px[i + 1] = px[i + 2] = v;
  }
  ctx.putImageData(image, 0, 0);

  const { createWorker } = await import("tesseract.js");
  const worker = await createWorker("eng");
  try {
    const { data } = await worker.recognize(canvas, {}, { text: true, blocks: true });
    if (!data.blocks) return data.text;
    return data.blocks
      .flatMap((block) => block.paragraphs)
      .flatMap((paragraph) => paragraph.lines)
      .map((line) => rowText(line.words.map(({ text, bbox }) => ({ text, x0: bbox.x0, x1: bbox.x1, height: bbox.y1 - bbox.y0 }))))
      .join("\n");
  } finally {
    await worker.terminate();
  }
}
