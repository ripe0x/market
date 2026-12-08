/* Opaque, looping GIF89a export. Each frame is generated and compressed in turn. */
(function (root, factory) {
  const api = factory(root);
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.ScoreGIF = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function (root) {
  'use strict';

  function abort(signal) {
    if (signal?.aborted) {
      const error = new Error('Export cancelled.'); error.name = 'AbortError'; throw error;
    }
  }
  const pause = () => new Promise(resolve => setTimeout(resolve, 0));
  function le16(value) { return [value & 255, (value >>> 8) & 255]; }
  function ascii(text) { return Array.from(text, char => char.charCodeAt(0)); }
  function checkRaster(frame) {
    if (!frame || !Number.isInteger(frame.width) || !Number.isInteger(frame.height) || frame.width < 1 || frame.height < 1 || frame.width > 4096 || frame.height > 4096) throw new Error('The renderer returned an invalid raster size.');
    if (!Array.isArray(frame.palette) || !frame.palette.length || frame.palette.length > 256 || frame.palette.some(color => !/^#[0-9a-fA-F]{6}$/.test(color))) throw new Error('The renderer must supply 1 to 256 opaque RGB colors.');
    if (!(frame.pixels instanceof Uint8Array) || frame.pixels.length !== frame.width * frame.height) throw new Error('The renderer returned an invalid indexed field.');
    for (const index of frame.pixels) if (index >= frame.palette.length) throw new Error('A raster pixel has no palette color.');
    return frame;
  }
  function colorTable(palette) {
    const bits = Math.max(1, Math.ceil(Math.log2(palette.length))), table = new Uint8Array((1 << bits) * 3);
    palette.forEach((color, index) => {
      table[index * 3] = parseInt(color.slice(1, 3), 16);
      table[index * 3 + 1] = parseInt(color.slice(3, 5), 16);
      table[index * 3 + 2] = parseInt(color.slice(5, 7), 16);
    });
    return { bits, table, minimum: Math.max(2, bits) };
  }

  /* GIF LZW starts with a clear code and allows codes up to 12 bits. The
     compressor adds dictionary entries one code ahead of the decoder, so
     growth occurs after nextCode passes the current width's boundary. The
     final data code can advance the decoder across that same boundary. */
  function lzw(frame, width, height, minimum, signal) {
    const blocks = [], buffer = new Uint8Array(255);
    let used = 0, byteLength = 0, bits = 0, bitCount = 0;
    function byte(value) {
      buffer[used++] = value;
      if (used === 255) {
        const block = new Uint8Array(256); block[0] = 255; block.set(buffer, 1);
        blocks.push(block); byteLength += 256; used = 0;
      }
    }
    function code(value, widthBits) {
      bits |= value << bitCount; bitCount += widthBits;
      while (bitCount >= 8) { byte(bits & 255); bits >>>= 8; bitCount -= 8; }
    }
    const clear = 1 << minimum, end = clear + 1;
    let nextCode = end + 1, codeWidth = minimum + 1;
    // The bounded open-addressing table avoids strings and per-pixel objects.
    const keys = new Uint32Array(8192), values = new Uint16Array(8192);
    function reset() { keys.fill(0); nextCode = end + 1; codeWidth = minimum + 1; }
    const sourceX = new Uint16Array(width);
    for (let x = 0; x < width; x++) sourceX[x] = Math.min(frame.width - 1, Math.floor((x + .5) * frame.width / width));
    code(clear, codeWidth);
    let prefix = -1;
    for (let y = 0; y < height; y++) {
      if (!(y & 127)) abort(signal);
      const row = Math.min(frame.height - 1, Math.floor((y + .5) * frame.height / height)) * frame.width;
      for (let x = 0; x < width; x++) {
        const pixel = frame.pixels[row + sourceX[x]];
        if (prefix < 0) { prefix = pixel; continue; }
        const key = ((prefix << 8) | pixel) + 1;
        let slot = (Math.imul(key, 0x9e3779b1) >>> 19);
        while (keys[slot] && keys[slot] !== key) slot = (slot + 1) & 8191;
        if (keys[slot] === key) { prefix = values[slot]; continue; }
        code(prefix, codeWidth);
        if (nextCode < 4096) {
          keys[slot] = key; values[slot] = nextCode++;
          if (nextCode > (1 << codeWidth) && codeWidth < 12) codeWidth++;
        } else { code(clear, codeWidth); reset(); }
        prefix = pixel;
      }
    }
    if (prefix >= 0) {
      code(prefix, codeWidth);
      if (nextCode === (1 << codeWidth) && codeWidth < 12) codeWidth++;
    }
    code(end, codeWidth);
    if (bitCount) byte(bits & 255);
    if (used) {
      const block = new Uint8Array(used + 1); block[0] = used; block.set(buffer.subarray(0, used), 1);
      blocks.push(block); byteLength += block.length;
    }
    const result = new Uint8Array(byteLength + 1); let offset = 0;
    for (const block of blocks) { result.set(block, offset); offset += block.length; }
    // Final zero is the image-data sub-block terminator.
    return result;
  }

  async function sequence(count, getRaster, options = {}) {
    if (!Number.isInteger(count) || count < 1 || count > 512) throw new Error('Choose between 1 and 512 frames.');
    const signal = options.signal;
    abort(signal);
    let first = checkRaster(await getRaster(0));
    const width = options.width == null ? first.width : options.width;
    if (!Number.isInteger(width) || width < 1 || width > 4096) throw new Error('GIF width must be an integer from 1 to 4096 pixels.');
    const height = Math.round(width * first.height / first.width);
    if (height < 1 || height > 8192) throw new Error('The requested GIF is too tall.');
    const delay = options.delay == null ? 200 : options.delay;
    if (!Number.isFinite(delay) || delay < 10 || delay > 655350) throw new Error('Frame duration must be between 10 and 655350 milliseconds.');
    const centiseconds = Math.round(delay / 10), firstTable = colorTable(first.palette);
    const header = new Uint8Array([...ascii('GIF89a'), ...le16(width), ...le16(height), 0xf0 | (firstTable.bits - 1), 0, 0]);
    const loop = new Uint8Array([0x21, 0xff, 11, ...ascii('NETSCAPE2.0'), 3, 1, 0, 0, 0]);
    const parts = [header, firstTable.table, loop];
    const sourceWidth = first.width, sourceHeight = first.height;
    options.onProgress?.(0, count);
    await pause();
    for (let index = 0; index < count; index++) {
      abort(signal);
      const frame = index ? checkRaster(await getRaster(index)) : first;
      if (frame.width !== sourceWidth || frame.height !== sourceHeight) throw new Error('All frames must share the same canvas dimensions.');
      const palette = colorTable(frame.palette);
      parts.push(new Uint8Array([0x21, 0xf9, 4, 4, ...le16(centiseconds), 0, 0]));
      parts.push(new Uint8Array([0x2c, 0, 0, 0, 0, ...le16(width), ...le16(height), 0x80 | (palette.bits - 1)]));
      parts.push(palette.table, new Uint8Array([palette.minimum]), lzw(frame, width, height, palette.minimum, signal));
      first = null;
      options.onProgress?.(index + 1, count);
      // Give rendering, progress and cancellation a turn between every frame.
      await pause();
    }
    abort(signal); parts.push(new Uint8Array([0x3b]));
    return new Blob(parts, { type: 'image/gif' });
  }

  async function makeGIF(addresses, options = {}) {
    if (!Array.isArray(addresses)) throw new Error('Provide a list of addresses.');
    const engine = root.ScoreSystem;
    if (!engine || typeof engine.raster !== 'function') throw new Error('The score renderer is unavailable.');
    const treatment = options.treatment || 'canonical';
    // Sample freshly generated geometry at output pixel centers. No prior image
    // or pre-existing GIF is enlarged, and only one source frame is held at once.
    return sequence(addresses.length, index => engine.raster(addresses[index], treatment), { ...options, width: options.width ?? 1600 });
  }
  async function encodeFrames(frames, options = {}) {
    if (!Array.isArray(frames)) throw new Error('Provide indexed raster frames.');
    return sequence(frames.length, index => frames[index], options);
  }
  return Object.freeze({ makeGIF, encodeFrames, encodeSequence: sequence });
});
