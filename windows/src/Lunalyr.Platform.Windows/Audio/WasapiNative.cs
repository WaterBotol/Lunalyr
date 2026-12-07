// The Windows Core Audio interfaces System audio uses, as source-generated COM (Native AOT safe). Only what loopback
// capture of the default output device, its notifications and its peak meter need: no render client, no session
// control, nothing that can play a sound. Karaoke scoring adds listing the capture endpoints with their names and
// formats (the property store) and capturing one (WasapiCapture.cs): still nothing that plays.

using System.Runtime.InteropServices;
using System.Runtime.InteropServices.Marshalling;

namespace Lunalyr.Platform.Audio;

internal enum DataFlow { Render = 0, Capture = 1, All = 2 }

internal enum DeviceRole { Console = 0, Multimedia = 1, Communications = 2 }

[StructLayout(LayoutKind.Sequential)]
internal struct PropertyKey
{
    public Guid FormatId;
    public uint PropertyId;
}

[GeneratedComInterface, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6")]
internal partial interface IMMDeviceEnumerator
{
    [PreserveSig] int EnumAudioEndpoints(DataFlow flow, uint stateMask, out nint devices);
    [PreserveSig] int GetDefaultAudioEndpoint(DataFlow flow, DeviceRole role, out IMMDevice? device);
    [PreserveSig] int GetDevice([MarshalAs(UnmanagedType.LPWStr)] string id, out IMMDevice? device);
    [PreserveSig] int RegisterEndpointNotificationCallback(IMMNotificationClient client);
    [PreserveSig] int UnregisterEndpointNotificationCallback(IMMNotificationClient client);
}

[GeneratedComInterface, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E")]
internal partial interface IMMDeviceCollection
{
    [PreserveSig] int GetCount(out uint count);
    [PreserveSig] int Item(uint index, out IMMDevice? device);
}

/// <summary>A <c>PROPVARIANT</c> (24 bytes on x64): the type, then a 16-byte union read as two pointers.</summary>
[StructLayout(LayoutKind.Sequential)]
internal struct PropVariant
{
    public ushort Type;
    public ushort Reserved1, Reserved2, Reserved3;
    public nint First;
    public nint Second;
}

[GeneratedComInterface, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99")]
internal partial interface IPropertyStore
{
    [PreserveSig] int GetCount(out uint count);
    [PreserveSig] int GetAt(uint index, out PropertyKey key);
    [PreserveSig] int GetValue(in PropertyKey key, out PropVariant value);
}

[GeneratedComInterface, Guid("D666063F-1587-4E43-81F1-B948E807363F")]
internal partial interface IMMDevice
{
    [PreserveSig] int Activate(in Guid iid, uint context, nint activationParams, out nint instance);
    [PreserveSig] int OpenPropertyStore(uint access, out nint store);
    [PreserveSig] int GetId(out nint id);
    [PreserveSig] int GetState(out uint state);
}

[GeneratedComInterface, Guid("7991EEC9-7E89-4D85-8390-6C703CEC60C0")]
internal partial interface IMMNotificationClient
{
    [PreserveSig] int OnDeviceStateChanged(nint deviceId, uint newState);
    [PreserveSig] int OnDeviceAdded(nint deviceId);
    [PreserveSig] int OnDeviceRemoved(nint deviceId);
    [PreserveSig] int OnDefaultDeviceChanged(DataFlow flow, DeviceRole role, nint deviceId);
    [PreserveSig] int OnPropertyValueChanged(nint deviceId, PropertyKey key);
}

[GeneratedComInterface, Guid("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2")]
internal partial interface IAudioClient
{
    [PreserveSig] int Initialize(int shareMode, uint streamFlags, long bufferDuration, long periodicity, nint format, nint sessionGuid);
    [PreserveSig] int GetBufferSize(out uint frames);
    [PreserveSig] int GetStreamLatency(out long latency);
    [PreserveSig] int GetCurrentPadding(out uint frames);
    [PreserveSig] int IsFormatSupported(int shareMode, nint format, out nint closest);
    [PreserveSig] int GetMixFormat(out nint format);
    [PreserveSig] int GetDevicePeriod(out long defaultPeriod, out long minimumPeriod);
    [PreserveSig] int Start();
    [PreserveSig] int Stop();
    [PreserveSig] int Reset();
    [PreserveSig] int SetEventHandle(nint handle);
    [PreserveSig] int GetService(in Guid iid, out nint service);
}

[GeneratedComInterface, Guid("C8ADBD64-E71E-48a0-A4DE-185C395CD317")]
internal partial interface IAudioCaptureClient
{
    [PreserveSig] int GetBuffer(out nint data, out uint frames, out uint flags, out ulong devicePosition, out ulong qpcPosition);
    [PreserveSig] int ReleaseBuffer(uint frames);
    [PreserveSig] int GetNextPacketSize(out uint frames);
}

[GeneratedComInterface, Guid("C02216F6-8C67-4B5B-9D00-D008E73E0064")]
internal partial interface IAudioMeterInformation
{
    [PreserveSig] int GetPeakValue(out float peak);
    [PreserveSig] int GetMeteringChannelCount(out uint count);
    [PreserveSig] int GetChannelsPeakValues(uint count, nint peaks);
    [PreserveSig] int QueryHardwareSupport(out uint mask);
}

internal static partial class WasapiNative
{
    public static readonly Guid ClsidMMDeviceEnumerator = new("BCDE0395-E52F-467C-8E3D-C4579291692E");
    public static readonly Guid IidMMDeviceEnumerator = new("A95664D2-9614-4F35-A746-DE8DB63617E6");
    public static readonly Guid IidAudioClient = new("1CB9AD4C-DBFA-4c32-B178-C2F568A703B2");
    public static readonly Guid IidAudioCaptureClient = new("C8ADBD64-E71E-48a0-A4DE-185C395CD317");
    public static readonly Guid IidAudioMeterInformation = new("C02216F6-8C67-4B5B-9D00-D008E73E0064");
    public static readonly Guid SubtypePcm = new("00000001-0000-0010-8000-00aa00389b71");
    public static readonly Guid SubtypeIeeeFloat = new("00000003-0000-0010-8000-00aa00389b71");

    public static readonly Guid IidPropertyStore = new("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99");

    /// <summary>The endpoint's friendly name ("Microphone (Shure MV7)").</summary>
    public static readonly PropertyKey DeviceFriendlyName = new() { FormatId = new("a45c254e-df1c-4efd-8020-67d146a850e0"), PropertyId = 14 };
    /// <summary>The bus the device's driver enumerates it on ("USB", "BTHENUM", "HDAUDIO").</summary>
    public static readonly PropertyKey DeviceEnumeratorName = new() { FormatId = new("a45c254e-df1c-4efd-8020-67d146a850e0"), PropertyId = 24 };
    /// <summary>The shared-mode engine format, a <c>WAVEFORMATEX</c> blob: its channel count is the endpoint's inputs.</summary>
    public static readonly PropertyKey AudioEngineDeviceFormat = new() { FormatId = new("f19f064d-082c-4e27-bc73-6882a1bb8e4c"), PropertyId = 0 };

    public const uint DeviceStateActive = 0x1;
    public const uint StgmRead = 0;
    public const ushort VtLpwstr = 31, VtBlob = 65;
    public const int EAccessDenied = unchecked((int)0x80070005);
    public const int ENotFound = unchecked((int)0x80070490);

    public const uint ClsctxAll = 0x17;
    public const int SharedMode = 0;
    public const uint StreamFlagsLoopback = 0x00020000;
    public const uint StreamFlagsEventCallback = 0x00040000;
    public const uint BufferFlagsDataDiscontinuity = 0x1;
    public const uint BufferFlagsSilent = 0x2;
    public const int AudclntEDeviceInvalidated = unchecked((int)0x88890004);
    public const int AudclntEServiceNotRunning = unchecked((int)0x88890010);
    public const ushort WaveFormatPcm = 1, WaveFormatIeeeFloat = 3, WaveFormatExtensible = 0xFFFE;

    public static StrategyBasedComWrappers Wrappers { get; } = new();

    [LibraryImport("ole32.dll")]
    public static partial int CoInitializeEx(nint reserved, uint coInit);

    [LibraryImport("ole32.dll")]
    public static partial void CoUninitialize();

    [LibraryImport("ole32.dll")]
    public static partial int CoCreateInstance(in Guid clsid, nint outer, uint context, in Guid iid, out nint instance);

    [LibraryImport("ole32.dll")]
    public static partial void CoTaskMemFree(nint memory);

    [LibraryImport("ole32.dll")]
    public static partial int PropVariantClear(ref PropVariant value);

    [LibraryImport("kernel32.dll", EntryPoint = "CreateEventW", SetLastError = true)]
    public static partial nint CreateEvent(nint attributes, [MarshalAs(UnmanagedType.Bool)] bool manualReset,
        [MarshalAs(UnmanagedType.Bool)] bool initialState, nint name);

    [LibraryImport("kernel32.dll")]
    public static partial uint WaitForSingleObject(nint handle, uint milliseconds);

    [LibraryImport("kernel32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static partial bool CloseHandle(nint handle);

    /// <summary>A new device enumerator, on a thread that has initialised COM.</summary>
    public static IMMDeviceEnumerator CreateEnumerator()
    {
        Check(CoCreateInstance(ClsidMMDeviceEnumerator, 0, ClsctxAll, IidMMDeviceEnumerator, out var instance), "creating the device enumerator");
        return Wrap<IMMDeviceEnumerator>(instance);
    }

    /// <summary>Wraps a COM pointer (taking over its reference).</summary>
    public static T Wrap<T>(nint instance) where T : class
    {
        try
        {
            return (T)Wrappers.GetOrCreateObjectForComInstance(instance, CreateObjectFlags.UniqueInstance);
        }
        finally
        {
            Marshal.Release(instance);
        }
    }

    public static T Activate<T>(IMMDevice device, Guid iid) where T : class
    {
        Check(device.Activate(iid, ClsctxAll, 0, out var instance), $"activating {typeof(T).Name}");
        return Wrap<T>(instance);
    }

    public static string? Id(IMMDevice device)
    {
        if (device.GetId(out var id) < 0 || id == 0) return null;
        try
        {
            return Marshal.PtrToStringUni(id);
        }
        finally
        {
            CoTaskMemFree(id);
        }
    }

    public static void Check(int hr, string what)
    {
        if (hr < 0) throw new WasapiException(hr, what);
    }

    /// <summary>Releases a wrapped COM object now rather than at finalisation.</summary>
    public static void Release(object? com)
    {
        if (com is ComObject wrapper) wrapper.FinalRelease();
    }
}

/// <summary>A Core Audio call failed.</summary>
public sealed class WasapiException(int hresult, string what) : Exception($"Windows audio failed while {what} (0x{hresult:X8}).")
{
    public int Code { get; } = hresult;

    /// <summary>The device went away or was reconfigured: reconnect rather than report a fault.</summary>
    public bool DeviceGone => Code is WasapiNative.AudclntEDeviceInvalidated or WasapiNative.AudclntEServiceNotRunning;
}
