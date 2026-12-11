import { copyFileSync, mkdirSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const webRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const source = path.join(webRoot, "node_modules", "maplibre-gl", "dist");
const destination = path.join(webRoot, "public", "vendor", "maplibre-gl");

mkdirSync(destination, { recursive: true });
for (const file of ["maplibre-gl-worker.mjs"]) {
  copyFileSync(path.join(source, file), path.join(destination, file));
}
console.log("MapLibre worker assets copied to public/vendor/maplibre-gl");
