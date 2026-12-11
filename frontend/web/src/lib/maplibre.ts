"use client";

// MapLibre GL JS v6 requires an explicit worker URL when bundled.
// Serve both worker modules from the same origin so the worker's relative
// import of maplibre-gl-shared.mjs resolves in Next.js/Turbopack and Workers.
import { setWorkerUrl } from "maplibre-gl";

setWorkerUrl("/vendor/maplibre-gl/maplibre-gl-worker.mjs");

export * from "maplibre-gl";
