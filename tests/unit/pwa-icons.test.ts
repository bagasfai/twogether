import { readFileSync } from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";

const SIGNATURE = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

const cases: Array<[string, number]> = [
  ["icon-192.png", 192],
  ["icon-512.png", 512],
  ["icon-maskable-512.png", 512],
];

describe("pwa icons", () => {
  it.each(cases)("%s is a %i px square png", (name, size) => {
    const buf = readFileSync(path.join(process.cwd(), "public/icons", name));
    expect(buf.subarray(0, 8).equals(SIGNATURE)).toBe(true);
    expect(buf.readUInt32BE(16)).toBe(size);
    expect(buf.readUInt32BE(20)).toBe(size);
  });
});
