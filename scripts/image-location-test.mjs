#!/usr/bin/env node
// Fails when any image or video in the site carries location metadata.
// Built-in modules only, so it runs before dependencies are installed.
//
//   node scripts/image-location-test.mjs            scan the repository (and dist/ when built)
//   node scripts/image-location-test.mjs <path>...  scan particular files or folders
//
// It names the files and never prints the coordinates.
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { dirname, extname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { inflateSync } from 'node:zlib';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const MEDIA = new Set([
  '.jpg', '.jpeg', '.png', '.webp', '.avif', '.heic', '.heif', '.tif', '.tiff', '.gif',
  '.dng', '.svg', '.mp4', '.m4v', '.mov', '.webm',
]);
const SKIP = new Set(['node_modules', '.git', '.astro']);

function* walk(path) {
  if (statSync(path).isFile()) {
    if (MEDIA.has(extname(path).toLowerCase())) yield path;
    return;
  }
  for (const entry of readdirSync(path, { withFileTypes: true })) {
    if (SKIP.has(entry.name) || entry.isSymbolicLink()) continue;
    yield* walk(join(path, entry.name));
  }
}

// True when the TIFF/EXIF block starting at `at` points to a GPS directory with entries.
function exifHasGps(buf, at) {
  const little = buf[at] === 0x49;
  const u16 = (o) => (little ? buf.readUInt16LE(o) : buf.readUInt16BE(o));
  const u32 = (o) => (little ? buf.readUInt32LE(o) : buf.readUInt32BE(o));
  try {
    const ifd = at + u32(at + 4);
    const count = u16(ifd);
    if (count === 0 || count > 512) return false;
    for (let i = 0; i < count; i += 1) {
      const entry = ifd + 2 + i * 12;
      if (u16(entry) !== 0x8825) continue;
      const gps = at + u32(entry + 8);
      const n = u16(gps);
      // Real GPS directories hold tags 0-31; anything else is image data.
      return n > 0 && n <= 64 && u16(gps + 2) <= 31;
    }
  } catch {
    // Ran off the end: not an EXIF block.
  }
  return false;
}

const TIFF_HEADERS = [Buffer.from('II*\0', 'latin1'), Buffer.from('MM\0*', 'latin1')];
const TEXT_MARKERS = [
  'GPSLatitude', 'GPSLongitude', 'GPSPosition', // XMP
  'photoshop:City', 'Iptc4xmpCore:Location', 'LocationCreated', 'LocationShown', // XMP place names
  '\xa9xyz', 'com.apple.quicktime.location', // MP4 and MOV
].map((marker) => Buffer.from(marker, 'latin1'));

function bufferHasLocation(buf) {
  if (TEXT_MARKERS.some((marker) => buf.includes(marker))) return true;
  return TIFF_HEADERS.some((header) => {
    for (let at = buf.indexOf(header); at !== -1; at = buf.indexOf(header, at + 1)) {
      if (exifHasGps(buf, at)) return true;
    }
    return false;
  });
}

// PNG can hold compressed text (zTXt, iTXt), where XMP and EXIF may hide.
function* pngText(buf) {
  if (buf.length < 8 || buf.readUInt32BE(0) !== 0x89504e47) return;
  for (let at = 8; at + 12 <= buf.length; ) {
    const length = buf.readUInt32BE(at);
    const type = buf.toString('latin1', at + 4, at + 8);
    const data = buf.subarray(at + 8, at + 8 + length);
    if (type === 'zTXt' || type === 'iTXt') {
      for (let i = data.indexOf(0x78); i !== -1; i = data.indexOf(0x78, i + 1)) {
        try {
          const text = inflateSync(data.subarray(i));
          yield text;
          // ImageMagick and others store EXIF as hex lines ("Raw profile type exif").
          yield Buffer.from(text.toString('latin1').replace(/^\s*\S+\s+\d+\s+/, '').replace(/\s+/g, ''), 'hex');
          break;
        } catch {
          // Not the start of the compressed data.
        }
      }
    }
    at += 12 + length;
  }
}

const targets = process.argv.length > 2 ? process.argv.slice(2).map((p) => resolve(p)) : [ROOT];
let scanned = 0;
const found = [];
for (const target of targets) {
  for (const file of walk(target)) {
    scanned += 1;
    const buf = readFileSync(file);
    if (bufferHasLocation(buf) || [...pngText(buf)].some(bufferHasLocation)) found.push(file);
  }
}

if (found.length > 0) {
  console.error(`FAIL: ${found.length} of ${scanned} media files carry location metadata:`);
  for (const file of found) console.error(`  ${relative(process.cwd(), file)}`);
  console.error('Remove the metadata before committing.');
  process.exit(1);
}
if (scanned === 0) {
  console.error('FAIL: no media files found to check.');
  process.exit(1);
}
console.log(`PASS: ${scanned} media files checked, none carry location metadata.`);
