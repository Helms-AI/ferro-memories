# FerroMemories website

A worker keeps an archive at night. Each drawer is one kind of memory.

## Work on it
- `npm ci`, then `npm run dev`. `npm run build` writes the static site to `dist/`.
- `content/docs/*.md` are the documentation pages. `nav.json` sets their order.

## Parts
- `src/tokens.css`: the Ferro brand's values for colour, type, space, radius and motion. `data-theme` on a section changes its colour mode.
- `src/drawers.ts`: the archive drawers on the front page.
- `src/memory.ts`: the sample memory.
- `public/images/app-*.avif`: real pictures of the app with sample data.
- The other pictures in `public/images`: the worker, made with Asset Forge.

## Before you change it
- Every claim was tested with FerroMemories 0.1.0 or read in its source. Test again after a new release, and update `content/docs/limits.md`.
- Check it at 1920, 1440, 1024, 820 and 390 pixels, and with reduced motion.
- Text meets WCAG 2.2 AAA contrast, and controls are at least 44 pixels high.
