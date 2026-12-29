// Reads the words of picture.png with tesseract.js, as the website does (src/lib/ocr.ts), and gives
// them to the app: `phone` is PlayerPicture.kt, which also hands this page every file it asks for.
(async () => {
  try {
    const here = location.origin;
    const worker = await Tesseract.createWorker("eng", 1, {
      workerPath: `${here}/worker.min.js`, workerBlobURL: false, corePath: `${here}/tesseract-core-simd-lstm.js`,
      langPath: here, gzip: false, cacheMethod: "none",
    });
    const { data } = await worker.recognize(`${here}/picture.png`, {}, { text: true, blocks: true });
    const rows = data.blocks
      ? data.blocks.flatMap((block) => block.paragraphs).flatMap((paragraph) => paragraph.lines)
          .map((line) => line.words.map(({ text, bbox }) => ({ text, x0: bbox.x0, x1: bbox.x1, height: bbox.y1 - bbox.y0 })))
      : data.text.split("\n").map((text) => [{ text, x0: 0, x1: 0, height: 0 }]);
    phone.read(JSON.stringify(rows));
  } catch {
    phone.failed();
  }
})();
