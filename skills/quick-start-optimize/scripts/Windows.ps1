# Fixed Windows API calls. fWinIni=0 intentionally leaves the saved profile untouched.
# https://learn.microsoft.com/windows/win32/api/winuser/nf-winuser-systemparametersinfow
if (!('QuickStartOptimize.UserPreferences' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace QuickStartOptimize {
    public static class UserPreferences {
        [StructLayout(LayoutKind.Sequential)]
        private struct AnimationInfo { public uint Size; public int Animate; }
        [DllImport("user32.dll", EntryPoint="SystemParametersInfoW", ExactSpelling=true)]
        private static extern bool ReadDelay(uint action, uint ui, out uint result, uint flags);
        [DllImport("user32.dll", EntryPoint="SystemParametersInfoW", ExactSpelling=true)]
        private static extern bool WriteDelay(uint action, uint ui, IntPtr value, uint flags);
        [DllImport("user32.dll", EntryPoint="SystemParametersInfoW", ExactSpelling=true)]
        private static extern bool Animation(uint action, uint ui, ref AnimationInfo info, uint flags);
        public static int MenuDelay() {
            uint value;
            if (!ReadDelay(0x006A, 0, out value, 0)) throw new InvalidOperationException();
            return checked((int)value);
        }
        public static void SetMenuDelay(int value) {
            if (value < 200 || value > 65535) throw new ArgumentOutOfRangeException();
            if (!WriteDelay(0x006B, (uint)value, IntPtr.Zero, 0)) throw new InvalidOperationException();
        }
        public static int WindowMotion(int value) {
            AnimationInfo info = new AnimationInfo();
            info.Size = (uint)Marshal.SizeOf(typeof(AnimationInfo));
            if (value < -1 || value > 1) throw new ArgumentOutOfRangeException();
            info.Animate = value;
            if (!Animation(value == -1 ? 0x0048u : 0x0049u, info.Size, ref info, 0))
                throw new InvalidOperationException();
            return info.Animate;
        }
    }
}
'@
}
function Get-SavedPreference($Setting) {
    $value = if ($Setting -eq 'MenuDelay') {
        Get-ItemPropertyValue -LiteralPath 'HKCU:\Control Panel\Desktop' -Name MenuShowDelay -ErrorAction Stop
    } else {
        Get-ItemPropertyValue -LiteralPath 'HKCU:\Control Panel\Desktop\WindowMetrics' -Name MinAnimate -ErrorAction Stop
    }
    if ([string]$value -cnotmatch '\A[0-9]{1,5}\z') { throw 'Unavailable' }
    [int]$value
}
function Get-ActivePreference($Setting) {
    if ($Setting -eq 'MenuDelay') { [QuickStartOptimize.UserPreferences]::MenuDelay() }
    else { [QuickStartOptimize.UserPreferences]::WindowMotion(-1) }
}
function Set-ActivePreference($Setting, [int]$Value) {
    if ($Setting -eq 'MenuDelay') { [QuickStartOptimize.UserPreferences]::SetMenuDelay($Value) }
    else { [void][QuickStartOptimize.UserPreferences]::WindowMotion($Value) }
}
