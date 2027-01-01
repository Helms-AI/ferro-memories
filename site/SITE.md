# FerroMemories

## Parts
- `src/tokens.css`: the brand's values. Use these variables for colour, type, space, radius and motion. `data-theme="light"` or `"dark"` on a section gives that section the other colour mode.
- `src/motion.ts`: every `[data-scene]` gets `--progress` from 0 to 1 as it crosses the screen, and `--pin` while a tall scene holds its `[data-pin]` child. `[data-reveal]` gets `data-seen` once it is visible. The page gets `--scroll`, `--pointer-x` and `--pointer-y`.
- `src/stage.ts`: a WebGPU scene that falls back to WebGL 2. Build the scene in `compose`.

## Before it is done
- Every claim comes from a source: Helms-AI/ferro-memories, Helms-AI/ferro. `repo_brief` names the file and line.
- The page reads well with reduced motion, and without the 3D scene.
- `app_diagnostics` shows no problems and close to 60 frames a second.
- `app_capture` looks right at 1440, 820 and 390 pixels, from top to bottom.
