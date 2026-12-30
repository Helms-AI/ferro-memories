using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;

namespace FerroMemories.Windows;

/// <summary>
/// Windows Credential Manager (CredReadW / CredWriteW / CredDeleteW) + DPAPI wrapper.
/// Zero plaintext disk fallback: throws InvalidOperationException on OS vault failure.
/// </summary>
public sealed class Win32CredentialStore
{
    public const string ServicePrefix = "FerroMemories:";
    private const uint CredTypeGeneric = 1;
    private const uint CredPersistLocalMachine = 2;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct CREDENTIAL
    {
        public uint Flags;
        public uint Type;
        public string TargetName;
        public string Comment;
        public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten;
        public uint CredentialBlobSize;
        public nint CredentialBlob;
        public uint Persist;
        public uint AttributeCount;
        public nint Attributes;
        public string TargetAlias;
        public string UserName;
    }

    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool CredWriteW([In] ref CREDENTIAL userCredential, [In] uint flags);

    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool CredReadW(string target, uint type, int reservedFlag, out nint credentialPtr);

    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool CredDeleteW(string target, uint type, int flags);

    [DllImport("advapi32.dll", SetLastError = true)]
    private static extern void CredFree(nint buffer);

    public static byte[] ProtectDpapi(byte[] plaintext, byte[]? entropy = null) =>
        ProtectedData.Protect(plaintext, entropy, DataProtectionScope.CurrentUser);

    public static byte[] UnprotectDpapi(byte[] ciphertext, byte[]? entropy = null) =>
        ProtectedData.Unprotect(ciphertext, entropy, DataProtectionScope.CurrentUser);

    public void StoreSecret(string account, string secret)
    {
        var target = ServicePrefix + account;
        var protectedBytes = ProtectDpapi(Encoding.UTF8.GetBytes(secret));
        var blobPtr = Marshal.AllocHGlobal(protectedBytes.Length);
        try
        {
            Marshal.Copy(protectedBytes, 0, blobPtr, protectedBytes.Length);
            var cred = new CREDENTIAL
            {
                Type = CredTypeGeneric,
                TargetName = target,
                Comment = "FerroMemories DPAPI-sealed credential",
                CredentialBlobSize = (uint)protectedBytes.Length,
                CredentialBlob = blobPtr,
                Persist = CredPersistLocalMachine,
                UserName = account,
            };
            if (!CredWriteW(ref cred, 0))
            {
                throw new InvalidOperationException($"CredWriteW failed with Win32 error {Marshal.GetLastWin32Error()}.");
            }
        }
        finally
        {
            Marshal.FreeHGlobal(blobPtr);
        }
    }

    public string? LoadSecret(string account)
    {
        var target = ServicePrefix + account;
        if (!CredReadW(target, CredTypeGeneric, 0, out var credPtr)) return null;
        try
        {
            var cred = Marshal.PtrToStructure<CREDENTIAL>(credPtr);
            if (cred.CredentialBlob == nint.Zero || cred.CredentialBlobSize == 0) return null;
            var protectedBytes = new byte[cred.CredentialBlobSize];
            Marshal.Copy(cred.CredentialBlob, protectedBytes, 0, protectedBytes.Length);
            return Encoding.UTF8.GetString(UnprotectDpapi(protectedBytes));
        }
        finally
        {
            CredFree(credPtr);
        }
    }

    public bool DeleteSecret(string account) => CredDeleteW(ServicePrefix + account, CredTypeGeneric, 0);
}
