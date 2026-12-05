import { mkdir } from "node:fs/promises";
import path from "node:path";
import sharp from "sharp";

const root = process.cwd();
const source = path.join(root, "public/brand/jakbar-twogether.jpeg");
const outDir = path.join(root, "public/icons");
const BACKGROUND = "#f5fbff";
const MASKABLE_SIZE = 512;
const SAFE_RATIO = 0.8;

await mkdir(outDir, { recursive: true });

for (const size of [192, 512]) {
  await sharp(source)
    .resize(size, size, { fit: "cover" })
    .png()
    .toFile(path.join(outDir, `icon-${size}.png`));
}

const logoSize = Math.round(MASKABLE_SIZE * SAFE_RATIO);
const logo = await sharp(source)
  .resize(logoSize, logoSize, { fit: "cover" })
  .png()
  .toBuffer();

await sharp({
  create: {
    width: MASKABLE_SIZE,
    height: MASKABLE_SIZE,
    channels: 4,
    background: BACKGROUND,
  },
})
  .composite([{ input: logo, gravity: "center" }])
  .png()
  .toFile(path.join(outDir, "icon-maskable-512.png"));
