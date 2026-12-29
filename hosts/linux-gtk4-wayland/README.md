# FerroMemories — Linux GTK4 / Wayland Host (`hosts/linux-gtk4-wayland/`)

Typed Python 3.11+ GTK4 / Wayland parity host pairing with the cross-compiled pure-Ferro core object `.build/ferro-memories-core-linux.o` (`linux-aarch64`).

## Parity Features
- All 6 official `@ferro/theme@1` themes exported as GTK4 `@define-color` stylesheets (`ferro_memories_gtk4.py`).
- All 9 cognitive views + StatusNotifierItem Brain HUD menu (`build_status_notifier_menu`).
- Strict typed 4-layer `MemoryRouter`, `RedactorChain`, `libsecret` boundary, Ring-0 `E_RING_VIOLATION` guard, and Linux Smart Auto-Detect embedders (`router_and_synapse.py`).

## Verify Locally
```sh
python3 -m py_compile hosts/linux-gtk4-wayland/*.py
python3 hosts/linux-gtk4-wayland/ferro_memories_gtk4.py
```
