// Looping GIF export of the approved artwork. Thin wrapper over the vendored, byte-pinned
// ScoreGIF encoder (globalThis.ScoreGIF): it streams one frame at a time, generating each
// frame's raster from globalThis.ActionsPhrases.raster at the output width, so only one
// full-size raster is held at once and GIF pixels equal raster() exactly. Default: 100
// deterministic addresses (ActionsPhrases.corpus), 1600 x 2240, 200 ms per frame, looping.

export const COUNT = 100, WIDTH = 1600, HEIGHT = 2240, DELAY = 200;

/**
 * Encode a looping GIF and resolve to a Blob.
 * @param addresses  the frames' subject addresses; defaults to ActionsPhrases.corpus(COUNT, batch)
 * @param treatment  canonical | neutral | bw | wb
 * @param width      output width in pixels (height is width * 1.4)
 * @param delay      milliseconds per frame
 * @param batch      deterministic corpus batch when `addresses` is omitted
 * @param onProgress (done, total) => void
 * @param signal     AbortSignal to cancel between frames
 */
export function makeGif({ addresses, treatment = 'canonical', width = WIDTH, delay = DELAY, batch = 0, onProgress, signal } = {}) {
  const P = globalThis.ActionsPhrases, GIF = globalThis.ScoreGIF;
  if (!P || !GIF) throw Error('The score renderer is unavailable.');
  const list = addresses ?? P.corpus(COUNT, batch);
  return GIF.encodeSequence(list.length, index => P.raster(list[index], treatment, {}, width), { width, delay, onProgress, signal });
}
