param(
    [string]$DevicePattern = "Echo",
    [int]$IntervalSeconds = 45,
    [int]$PulseDurationMs = 1500,
    [ValidateSet("Pulse", "Continuous")]
    [string]$Mode = "Continuous",
    [switch]$FallbackToDefault,
    [switch]$RunOnce,
    [string]$LogFile = (Join-Path $PSScriptRoot "alexa-keep-alive.log")
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Write-Log {
    param(
        [string]$Message,
        [string]$Level = "INFO"
    )
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $line = "[$timestamp] [$Level] $Message"

    if (Test-Path $LogFile) {
        $info = Get-Item $LogFile -ErrorAction SilentlyContinue
        if ($info -and $info.Length -gt 204800) {
            $tail = Get-Content -Path $LogFile -Tail 200 -ErrorAction SilentlyContinue
            Set-Content -Path $LogFile -Value $tail -Encoding UTF8
        }
    }

    Add-Content -Path $LogFile -Value $line -Encoding UTF8
    if ($RunOnce -or [Environment]::UserInteractive) {
        Write-Output $line
    }
}

$mutex = $null
$hasHandle = $false

if (-not $RunOnce) {
    $createdNew = $false
    $mutex = New-Object System.Threading.Mutex($false, "Local\AlexaBluetoothKeepAlive", [ref]$createdNew)
    try {
        $hasHandle = $mutex.WaitOne(0, $false)
    }
    catch [System.Threading.AbandonedMutexException] {
        $hasHandle = $true
    }

    if (-not $hasHandle) {
        Write-Log "Another instance is already running. Exiting." "WARN"
        exit 0
    }
}

$csharpSource = @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;

public static class AlexaKeepAliveAudio
{
    public const uint WAVE_MAPPER = unchecked((uint)-1);
    private const uint CALLBACK_NULL = 0x00000000;
    private const uint WHDR_DONE = 0x00000001;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct WAVEOUTCAPSW
    {
        public ushort wMid;
        public ushort wPid;
        public uint vDriverVersion;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string szPname;
        public uint dwFormats;
        public ushort wChannels;
        public ushort wReserved1;
        public uint dwSupport;
    }

    [StructLayout(LayoutKind.Sequential, Pack = 1)]
    public struct WAVEFORMATEX
    {
        public ushort wFormatTag;
        public ushort nChannels;
        public uint nSamplesPerSec;
        public uint nAvgBytesPerSec;
        public ushort nBlockAlign;
        public ushort wBitsPerSample;
        public ushort cbSize;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct WAVEHDR
    {
        public IntPtr lpData;
        public uint dwBufferLength;
        public uint dwBytesRecorded;
        public IntPtr dwUser;
        public uint dwFlags;
        public uint dwLoops;
        public IntPtr lpNext;
        public IntPtr reserved;
    }

    [DllImport("winmm.dll")]
    private static extern uint waveOutGetNumDevs();

    [DllImport("winmm.dll", CharSet = CharSet.Unicode)]
    private static extern uint waveOutGetDevCapsW(UIntPtr uDeviceID, out WAVEOUTCAPSW pwoc, uint cbwoc);

    [DllImport("winmm.dll")]
    private static extern uint waveOutOpen(out IntPtr phwo, uint uDeviceID, ref WAVEFORMATEX pwfx, IntPtr dwCallback, IntPtr dwInstance, uint fdwOpen);

    [DllImport("winmm.dll")]
    private static extern uint waveOutPrepareHeader(IntPtr hwo, IntPtr pwh, uint cbwh);

    [DllImport("winmm.dll")]
    private static extern uint waveOutWrite(IntPtr hwo, IntPtr pwh, uint cbwh);

    [DllImport("winmm.dll")]
    private static extern uint waveOutUnprepareHeader(IntPtr hwo, IntPtr pwh, uint cbwh);

    [DllImport("winmm.dll")]
    private static extern uint waveOutReset(IntPtr hwo);

    [DllImport("winmm.dll")]
    private static extern uint waveOutClose(IntPtr hwo);

    public static string[] ListDevices()
    {
        uint count = waveOutGetNumDevs();
        List<string> devices = new List<string>();
        uint capsSize = (uint)Marshal.SizeOf(typeof(WAVEOUTCAPSW));

        for (uint i = 0; i < count; i++)
        {
            WAVEOUTCAPSW caps;
            uint res = waveOutGetDevCapsW(new UIntPtr(i), out caps, capsSize);
            if (res == 0)
            {
                devices.Add(i + ": " + caps.szPname);
            }
        }
        return devices.ToArray();
    }

    public static bool FindDevice(string pattern, out uint deviceId, out string matchedName)
    {
        deviceId = 0;
        matchedName = string.Empty;

        if (string.IsNullOrEmpty(pattern))
        {
            return false;
        }

        uint count = waveOutGetNumDevs();
        uint capsSize = (uint)Marshal.SizeOf(typeof(WAVEOUTCAPSW));

        for (uint i = 0; i < count; i++)
        {
            WAVEOUTCAPSW caps;
            uint res = waveOutGetDevCapsW(new UIntPtr(i), out caps, capsSize);
            if (res == 0 && !string.IsNullOrEmpty(caps.szPname))
            {
                if (caps.szPname.IndexOf(pattern, StringComparison.OrdinalIgnoreCase) >= 0)
                {
                    deviceId = i;
                    matchedName = caps.szPname;
                    return true;
                }
            }
        }
        return false;
    }

    public static int SendInaudiblePulse(uint deviceId, int durationMs)
    {
        if (durationMs < 100)
        {
            durationMs = 100;
        }

        const int sampleRate = 44100;
        const int channels = 2;
        int totalFrames = (int)((long)sampleRate * durationMs / 1000L);
        short[] samples = new short[totalFrames * channels];

        // Hann-windowed 18 Hz sine at peak amplitude 16 (~ -66 dBFS)
        double twoPiFreqOverRate = 2.0 * Math.PI * 18.0 / sampleRate;
        double denom = totalFrames > 1 ? (double)(totalFrames - 1) : 1.0;
        for (int n = 0; n < totalFrames; n++)
        {
            double hann = 0.5 * (1.0 - Math.Cos(2.0 * Math.PI * n / denom));
            double val = 16.0 * hann * Math.Sin(twoPiFreqOverRate * n);
            short s = (short)Math.Round(val);
            int idx = n * channels;
            samples[idx] = s;
            samples[idx + 1] = s;
        }

        WAVEFORMATEX fmt = new WAVEFORMATEX
        {
            wFormatTag = 1,
            nChannels = (ushort)channels,
            nSamplesPerSec = (uint)sampleRate,
            nAvgBytesPerSec = (uint)(sampleRate * channels * 2),
            nBlockAlign = (ushort)(channels * 2),
            wBitsPerSample = 16,
            cbSize = 0
        };

        IntPtr hWaveOut = IntPtr.Zero;
        IntPtr hdrPtr = IntPtr.Zero;
        GCHandle bufHandle = new GCHandle();
        bool bufPinned = false;
        bool prepared = false;
        uint hdrSize = (uint)Marshal.SizeOf(typeof(WAVEHDR));

        try
        {
            uint res = waveOutOpen(out hWaveOut, deviceId, ref fmt, IntPtr.Zero, IntPtr.Zero, CALLBACK_NULL);
            if (res != 0)
            {
                return (int)res;
            }

            bufHandle = GCHandle.Alloc(samples, GCHandleType.Pinned);
            bufPinned = true;

            WAVEHDR hdr = new WAVEHDR
            {
                lpData = bufHandle.AddrOfPinnedObject(),
                dwBufferLength = (uint)(samples.Length * sizeof(short)),
                dwBytesRecorded = 0,
                dwUser = IntPtr.Zero,
                dwFlags = 0,
                dwLoops = 0,
                lpNext = IntPtr.Zero,
                reserved = IntPtr.Zero
            };

            hdrPtr = Marshal.AllocHGlobal((int)hdrSize);
            Marshal.StructureToPtr(hdr, hdrPtr, false);

            res = waveOutPrepareHeader(hWaveOut, hdrPtr, hdrSize);
            if (res != 0)
            {
                return (int)res;
            }
            prepared = true;

            res = waveOutWrite(hWaveOut, hdrPtr, hdrSize);
            if (res != 0)
            {
                return (int)res;
            }

            int waited = 0;
            int timeoutMs = durationMs + 3000;
            while (waited < timeoutMs)
            {
                WAVEHDR current = (WAVEHDR)Marshal.PtrToStructure(hdrPtr, typeof(WAVEHDR));
                if ((current.dwFlags & WHDR_DONE) != 0)
                {
                    break;
                }
                Thread.Sleep(25);
                waited += 25;
            }

            return 0;
        }
        finally
        {
            if (hWaveOut != IntPtr.Zero)
            {
                waveOutReset(hWaveOut);
                if (prepared && hdrPtr != IntPtr.Zero)
                {
                    waveOutUnprepareHeader(hWaveOut, hdrPtr, hdrSize);
                }
                waveOutClose(hWaveOut);
            }
            if (hdrPtr != IntPtr.Zero)
            {
                Marshal.FreeHGlobal(hdrPtr);
            }
            if (bufPinned)
            {
                bufHandle.Free();
            }
        }
    }

    public static int RunContinuousStream(uint deviceId, string devicePattern, int maxSeconds)
    {
        const int sampleRate = 44100;
        const int channels = 2;
        const int bufferSeconds = 2;
        int totalFrames = sampleRate * bufferSeconds;
        uint hdrSize = (uint)Marshal.SizeOf(typeof(WAVEHDR));

        short[][] buffers = new short[2][];
        for (int b = 0; b < 2; b++)
        {
            buffers[b] = new short[totalFrames * channels];
        }

        // Exact 36 full cycles of 18 Hz over 2.0 seconds at peak amplitude 16 (~ -66 dBFS) for click-free seamless looping
        for (int n = 0; n < totalFrames; n++)
        {
            double angle = 2.0 * Math.PI * 36.0 * n / totalFrames;
            short s = (short)Math.Round(16.0 * Math.Sin(angle));
            int idx = n * channels;
            buffers[0][idx] = s;
            buffers[0][idx + 1] = s;
            buffers[1][idx] = s;
            buffers[1][idx + 1] = s;
        }

        WAVEFORMATEX fmt = new WAVEFORMATEX
        {
            wFormatTag = 1,
            nChannels = (ushort)channels,
            nSamplesPerSec = (uint)sampleRate,
            nAvgBytesPerSec = (uint)(sampleRate * channels * 2),
            nBlockAlign = (ushort)(channels * 2),
            wBitsPerSample = 16,
            cbSize = 0
        };

        IntPtr hWaveOut = IntPtr.Zero;
        IntPtr[] hdrPtrs = new IntPtr[2];
        GCHandle[] bufHandles = new GCHandle[2];
        bool[] bufPinned = new bool[2];
        bool[] prepared = new bool[2];

        try
        {
            uint res = waveOutOpen(out hWaveOut, deviceId, ref fmt, IntPtr.Zero, IntPtr.Zero, CALLBACK_NULL);
            if (res != 0)
            {
                return (int)res;
            }

            for (int k = 0; k < 2; k++)
            {
                bufHandles[k] = GCHandle.Alloc(buffers[k], GCHandleType.Pinned);
                bufPinned[k] = true;

                WAVEHDR hdr = new WAVEHDR
                {
                    lpData = bufHandles[k].AddrOfPinnedObject(),
                    dwBufferLength = (uint)(buffers[k].Length * sizeof(short)),
                    dwBytesRecorded = 0,
                    dwUser = IntPtr.Zero,
                    dwFlags = 0,
                    dwLoops = 0,
                    lpNext = IntPtr.Zero,
                    reserved = IntPtr.Zero
                };

                hdrPtrs[k] = Marshal.AllocHGlobal((int)hdrSize);
                Marshal.StructureToPtr(hdr, hdrPtrs[k], false);

                res = waveOutPrepareHeader(hWaveOut, hdrPtrs[k], hdrSize);
                if (res != 0)
                {
                    return (int)res;
                }
                prepared[k] = true;
            }

            for (int k = 0; k < 2; k++)
            {
                res = waveOutWrite(hWaveOut, hdrPtrs[k], hdrSize);
                if (res != 0)
                {
                    return (int)res;
                }
            }

            int stallMs = 0;
            int totalElapsedMs = 0;
            while (true)
            {
                Thread.Sleep(250);
                stallMs += 250;
                totalElapsedMs += 250;

                for (int k = 0; k < 2; k++)
                {
                    WAVEHDR current = (WAVEHDR)Marshal.PtrToStructure(hdrPtrs[k], typeof(WAVEHDR));
                    if ((current.dwFlags & WHDR_DONE) != 0)
                    {
                        if (!string.IsNullOrEmpty(devicePattern))
                        {
                            uint checkId;
                            string checkName;
                            if (!FindDevice(devicePattern, out checkId, out checkName) || checkId != deviceId)
                            {
                                return -2;
                            }
                        }

                        stallMs = 0;
                        current.dwFlags &= ~WHDR_DONE;
                        Marshal.StructureToPtr(current, hdrPtrs[k], false);

                        res = waveOutWrite(hWaveOut, hdrPtrs[k], hdrSize);
                        if (res != 0)
                        {
                            return (int)res;
                        }
                    }
                }

                if (maxSeconds > 0 && totalElapsedMs >= maxSeconds * 1000)
                {
                    return 0;
                }

                if (stallMs >= 6000)
                {
                    return -3;
                }
            }
        }
        finally
        {
            if (hWaveOut != IntPtr.Zero)
            {
                waveOutReset(hWaveOut);
                for (int k = 0; k < 2; k++)
                {
                    if (prepared[k] && hdrPtrs[k] != IntPtr.Zero)
                    {
                        waveOutUnprepareHeader(hWaveOut, hdrPtrs[k], hdrSize);
                    }
                }
                waveOutClose(hWaveOut);
            }
            for (int k = 0; k < 2; k++)
            {
                if (hdrPtrs[k] != IntPtr.Zero)
                {
                    Marshal.FreeHGlobal(hdrPtrs[k]);
                }
                if (bufPinned[k])
                {
                    bufHandles[k].Free();
                }
            }
        }
    }
}
"@

if (-not ("AlexaKeepAliveAudio" -as [type])) {
    Add-Type -TypeDefinition $csharpSource -Language CSharp
}

Write-Log "Alexa Keep-Alive started (Mode=$Mode, Pattern='$DevicePattern', Interval=${IntervalSeconds}s, Pulse=${PulseDurationMs}ms, RunOnce=$RunOnce)."

$lastState = "init"
$loggedFirstSuccess = $false

try {
    while ($true) {
        [uint32]$devId = 0
        [string]$matchedName = ""
        $found = [AlexaKeepAliveAudio]::FindDevice($DevicePattern, [ref]$devId, [ref]$matchedName)
        $patternArg = $DevicePattern

        if (-not $found -and $FallbackToDefault) {
            $devId = [AlexaKeepAliveAudio]::WAVE_MAPPER
            $matchedName = "Default Playback Device (WAVE_MAPPER)"
            $patternArg = ""
            $found = $true
        }

        if ($found) {
            if ($lastState -ne "connected:$matchedName") {
                Write-Log "Device detected [ID=$devId]: '$matchedName'."
                $lastState = "connected:$matchedName"
            }

            if ($Mode -eq "Continuous") {
                $maxSec = if ($RunOnce) { 5 } else { 0 }
                if ($RunOnce) {
                    Write-Log "Starting 5s continuous double-buffered test stream on '$matchedName'..."
                }
                else {
                    Write-Log "Starting continuous double-buffered keep-alive stream on '$matchedName'..."
                }

                $streamResult = [AlexaKeepAliveAudio]::RunContinuousStream($devId, $patternArg, $maxSec)

                if ($RunOnce) {
                    if ($streamResult -eq 0) {
                        Write-Log "Continuous test stream completed successfully (5s, MMRESULT=0) on '$matchedName'."
                        exit 0
                    }
                    else {
                        Write-Log "Continuous test stream failed (code=$streamResult) on '$matchedName'." "ERROR"
                        exit 1
                    }
                }
                else {
                    if ($streamResult -eq -2) {
                        Write-Log "Device '$matchedName' disconnected during continuous stream (code=-2). Waiting to reconnect..." "WARN"
                        $lastState = "disconnected"
                    }
                    elseif ($streamResult -eq -3) {
                        Write-Log "Audio stream stalled/dropped on '$matchedName' (code=-3). Reopening in 5s..." "WARN"
                        $lastState = "stalled"
                    }
                    else {
                        Write-Log "Continuous stream ended unexpectedly (MMRESULT=$streamResult) on '$matchedName'. Retrying in 5s..." "ERROR"
                        $lastState = "error"
                    }
                    Start-Sleep -Seconds 5
                }
            }
            else {
                $mmResult = [AlexaKeepAliveAudio]::SendInaudiblePulse($devId, $PulseDurationMs)

                if ($mmResult -eq 0) {
                    if ($RunOnce -or -not $loggedFirstSuccess) {
                        Write-Log "Inaudible keep-alive pulse sent successfully (${PulseDurationMs}ms, MMRESULT=0) to '$matchedName'."
                        $loggedFirstSuccess = $true
                    }
                    if ($RunOnce) {
                        exit 0
                    }
                }
                else {
                    Write-Log "Failed to send pulse to '$matchedName' (MMRESULT=$mmResult)." "ERROR"
                    $loggedFirstSuccess = $false
                    if ($RunOnce) {
                        exit 1
                    }
                }

                Start-Sleep -Seconds $IntervalSeconds
            }
        }
        else {
            if ($lastState -ne "disconnected") {
                $avail = ([AlexaKeepAliveAudio]::ListDevices() -join " | ")
                Write-Log "No audio device matching '$DevicePattern' found. Waiting... Available: [$avail]" "WARN"
                $lastState = "disconnected"
                $loggedFirstSuccess = $false
            }

            if ($RunOnce) {
                exit 1
            }
            Start-Sleep -Seconds 15
        }
    }
}
finally {
    if ($hasHandle -and $mutex) {
        try {
            $mutex.ReleaseMutex()
        }
        catch {
        }
    }
    if ($mutex) {
        $mutex.Dispose()
    }
}
