using System.Runtime.InteropServices;

namespace FerroMemories.Windows;

public sealed record TrayMenuItem(string Id, string Label, bool IsChecked = false);

/// <summary>
/// Win32 Shell_NotifyIconW system-tray Brain HUD host with Context Lens switcher & REM Sleep trigger.
/// </summary>
public sealed class TrayBrainHudHost : IDisposable
{
    private const uint NimAdd = 0x00000000;
    private const uint NimModify = 0x00000001;
    private const uint NimDelete = 0x00000002;
    private const uint NifMessage = 0x00000001;
    private const uint NifTip = 0x00000004;
    private const uint WmAppTrayCallback = 0x8001;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct NOTIFYICONDATAW
    {
        public uint cbSize;
        public nint hWnd;
        public uint uID;
        public uint uFlags;
        public uint uCallbackMessage;
        public nint hIcon;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
        public string szTip;
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    private static extern bool Shell_NotifyIconW(uint dwMessage, ref NOTIFYICONDATAW lpData);

    private NOTIFYICONDATAW _iconData;
    private bool _added;

    public string ActiveLens { get; set; } = "auto";
    public int AirlockPending { get; set; }
    public int AtomsCount { get; set; }

    public IReadOnlyList<TrayMenuItem> BuildMenu() =>
    [
        new("open_app", $"Open FerroMemories ({AtomsCount} atoms)"),
        new("lens_auto", "Lens: Auto (Repo + Global)", ActiveLens == "auto"),
        new("lens_repo", "Lens: This Repo Only", ActiveLens == "repo"),
        new("lens_all_work", "Lens: All Work Vaults", ActiveLens == "all_work"),
        new("lens_isolated", "Lens: Isolated Vault", ActiveLens == "isolated"),
        new("run_sleep", "Run REM Sleep Consolidation"),
        new("open_synapse", AirlockPending > 0 ? $"Synapse Airlock ({AirlockPending} awaiting review)" : "Synapse Airlock (clean)"),
        new("open_search", "Hybrid Search & Debugger"),
        new("quit", "Quit FerroMemories"),
    ];

    public bool Install(nint windowHandle)
    {
        _iconData = new NOTIFYICONDATAW
        {
            cbSize = (uint)Marshal.SizeOf<NOTIFYICONDATAW>(),
            hWnd = windowHandle,
            uID = 1001,
            uFlags = NifMessage | NifTip,
            uCallbackMessage = WmAppTrayCallback,
            szTip = "FerroMemories Brain HUD",
        };
        _added = Shell_NotifyIconW(NimAdd, ref _iconData);
        return _added;
    }

    public void UpdateTooltip(string tip)
    {
        if (!_added) return;
        _iconData.szTip = tip.Length > 127 ? tip[..127] : tip;
        Shell_NotifyIconW(NimModify, ref _iconData);
    }

    public void Dispose()
    {
        if (!_added) return;
        Shell_NotifyIconW(NimDelete, ref _iconData);
        _added = false;
    }
}
