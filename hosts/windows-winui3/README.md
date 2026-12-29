# FerroMemories — Windows WinUI 3 Host (`hosts/windows-winui3/`)

Typed Windows App SDK / WinUI 3 parity host pairing with the cross-compiled pure-Ferro core object `.build/ferro-memories-core-win64.obj` (`windows-x86_64`).

## Parity Features
- Frameless Ferro shell (`MainWindow.xaml`) with 2-bar chrome ceiling and all 6 official `@ferro/theme@1` palettes (`FerroCoreBridge.cs`).
- Windows Credential Locker (`WindowsCredentialLockerStore`) for Tier-2 BYO API keys and Ed25519 identity keys.
- Fail-closed `MemoryRouterAndAirlock.cs` enforcing Hard Security Floor (`E_SECRET_PATH_EXCLUDED`), isolated vaults, and Ring-0 sovereignty (`E_RING_VIOLATION`).
- Persistent NotifyIcon Brain HUD (`TrayBrainHudHost.cs`) matching macOS `TrayBrainHudController` 1:1.

## Build on Windows 11 (x64)
```powershell
dotnet build FerroMemories.csproj -c Release -r win-x64
```
