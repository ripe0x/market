// SVG and PNG export for the approved artwork. SVG is the renderer's own bytes
// (globalThis.ActionsPhrases.render); PNG is built from the same indexed raster the
// renderer and GIF use (ActionsPhrases.raster), so a PNG is the exact palette image at
// its pixel size, with no browser SVG rasterization in the path. Default 1600 x 2240.

const P = () => globalThis.ActionsPhrases;

/** SVG string for an address in any treatment (canonical, neutral, bw, wb). */
export const svg = (address, treatment = 'canonical') => P().render(address, treatment);

// ---- PNG (indexed, color type 3): no compression library needed ----

const CRC = (() => {
  const t = new Uint32Array(256);
  for (let n = 0; n < 256; n++) { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; t[n] = c >>> 0; }
  return t;
})();
function crc32(bytes) {
  let c = 0xffffffff;
  for (let i = 0; i < bytes.length; i++) c = CRC[(c ^ bytes[i]) & 255] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}
function adler32(bytes) {
  let a = 1, b = 0;
  for (let i = 0; i < bytes.length; i++) { a = (a + bytes[i]) % 65521; b = (b + a) % 65521; }
  return ((b << 16) | a) >>> 0;
}
const u32be = (a, p, n) => { a[p] = (n >>> 24) & 255; a[p + 1] = (n >>> 16) & 255; a[p + 2] = (n >>> 8) & 255; a[p + 3] = n & 255; };

// A growable byte sink. Typed-array set() only, so no large array spreads (which can
// exceed call-argument limits on multi-megabyte images).
function sink() {
  let buf = new Uint8Array(1 << 16), len = 0;
  const ensure = n => { if (len + n <= buf.length) return; let cap = buf.length; while (cap < len + n) cap *= 2; const b = new Uint8Array(cap); b.set(buf.subarray(0, len)); buf = b; };
  return {
    byte(v) { ensure(1); buf[len++] = v; },
    set(bytes) { ensure(bytes.length); buf.set(bytes, len); len += bytes.length; },
    get() { return buf.subarray(0, len); },
  };
}

function chunk(out, type, body) {
  const head = new Uint8Array(4 + body.length);
  for (let i = 0; i < 4; i++) head[i] = type.charCodeAt(i);
  head.set(body, 4);
  const lenPrefix = new Uint8Array(4); u32be(lenPrefix, 0, body.length);
  const crcSuffix = new Uint8Array(4); u32be(crcSuffix, 0, crc32(head));
  out.set(lenPrefix); out.set(head); out.set(crcSuffix);
}

// ponytail: stored (uncompressed) DEFLATE, so no compression library is pulled in. A 1600x2240
// PNG is ~3.6MB on disk; add a real deflate only if download size ever matters.
/** zlib stream wrapping `raw` as stored (uncompressed) DEFLATE blocks. */
function zlibStore(raw) {
  const out = sink();
  out.set(Uint8Array.of(0x78, 0x01));
  for (let i = 0; i < raw.length || i === 0; i += 65535) {
    const slice = raw.subarray(i, i + 65535), final = i + 65535 >= raw.length ? 1 : 0, len = slice.length;
    out.set(Uint8Array.of(final, len & 255, (len >>> 8) & 255, ~len & 255, (~len >>> 8) & 255));
    out.set(slice);
    if (!raw.length) break;
  }
  const adler = new Uint8Array(4); u32be(adler, 0, adler32(raw));
  out.set(adler);
  return out.get();
}

/**
 * PNG bytes for `address` in `treatment`, `width` pixels wide (height is width * 1.4).
 * Built from ActionsPhrases.raster, so it is byte-deterministic and matches the GIF raster.
 */
export function png(address, treatment = 'canonical', width = 1600) {
  const frame = P().raster(address, treatment, {}, width), { height, palette, pixels } = frame;
  // Scanlines: a 0 filter byte then one palette index per pixel.
  const raw = new Uint8Array(height * (width + 1));
  for (let y = 0; y < height; y++) raw.set(pixels.subarray(y * width, (y + 1) * width), y * (width + 1) + 1);
  const plte = new Uint8Array(palette.length * 3);
  palette.forEach((color, i) => { plte[i * 3] = parseInt(color.slice(1, 3), 16); plte[i * 3 + 1] = parseInt(color.slice(3, 5), 16); plte[i * 3 + 2] = parseInt(color.slice(5, 7), 16); });
  const ihdr = new Uint8Array(13); u32be(ihdr, 0, width); u32be(ihdr, 4, height); ihdr[8] = 8; ihdr[9] = 3;
  const out = sink();
  out.set(Uint8Array.of(137, 80, 78, 71, 13, 10, 26, 10));
  chunk(out, 'IHDR', ihdr);
  chunk(out, 'PLTE', plte);
  chunk(out, 'IDAT', zlibStore(raw));
  chunk(out, 'IEND', new Uint8Array(0));
  return out.get();
}
