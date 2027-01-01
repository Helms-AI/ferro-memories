# FerroMemories website

One steel core, drawn with WebGPU, comes apart layer by layer as the page scrolls. Each part of the core is one of the four memory layers.

## Work on it
- `npm ci`, then `npm run dev`. `npm run build` writes the static site to `dist/`.
- `content/docs/*.md` are the documentation pages. `nav.json` sets their order.

## Parts
- `src/tokens.css`: the Ferro brand's values for colour, type, space, radius and motion. `data-theme` on a section changes its colour mode.
- `src/stage.ts`: the 3D core. It falls back to WebGL 2, then to `public/core.avif`. It stops moving by itself after four seconds.
- `src/memory.ts` and `src/rings.ts`: the sample memory and the privacy rings.
- `public/images/app-*.avif`: real pictures of the app with sample data.
- `public/images/night-*.avif` and `plates.avif`: pictures made with Asset Forge.

## Before you change it
- Every claim was tested with FerroMemories 0.1.0 or read in its source. Test again after a new release, and update `content/docs/limits.md`.
- Check it at 1920, 1440, 1024, 820 and 390 pixels, with reduced motion, and without the 3D core.
- Text meets WCAG 2.2 AAA contrast, and controls are at least 44 pixels high.
