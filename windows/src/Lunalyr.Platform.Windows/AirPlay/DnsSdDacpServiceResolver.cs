// Finds a sender's remote-control service through Windows' own DNS-SD (dnsapi.dll, Windows 10 1809+), as the
// advertiser publishes ours. The instance name is known from the sender's DACP-ID, so DnsServiceResolve asks for it
// directly (no DnsServiceBrowse of every _dacp._tcp service on the network). The answer comes once, through a callback;
// the instance it carries is freed with DnsServiceFreeInstance (the callback's documented rule). Layouts follow windns.h
// (SDK 10.0.26100.0). Native memory is freed only by whichever of the callback and a cancel call finishes last; if the
// callback never comes it is leaked rather than freed under dnsapi's feet.
// Not exercised by tests (it would query the real network); only AirPlayReceiver creates one, and only a command sent
// from the UI makes it resolve.

using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Net;

namespace Lunalyr.Platform.AirPlay;

/// <summary>Resolves DACP services with Windows' mDNS.</summary>
public sealed partial class DnsSdDacpServiceResolver : IDacpServiceResolver
{
    private const uint DnsQueryRequestVersion1 = 1;
    private const uint DnsRequestPending = 9506;
    private const uint ErrorSuccess = 0;

    public Task<DacpService?> ResolveAsync(string serviceName, CancellationToken cancellationToken)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(serviceName);
        if (cancellationToken.IsCancellationRequested) return Task.FromCanceled<DacpService?>(cancellationToken);
        return Resolution.Start(serviceName, cancellationToken);
    }

    public void Dispose()
    {
        // Resolves under way end with their callers' tokens.
    }

    [StructLayout(LayoutKind.Sequential)]
    private unsafe struct DnsServiceResolveRequest
    {
        public uint Version;
        public uint InterfaceIndex;
        public nint QueryName;
        public delegate* unmanaged[Stdcall]<uint, nint, nint, void> Callback;
        public nint QueryContext;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct DnsServiceCancel
    {
        public nint Reserved;
    }

    [StructLayout(LayoutKind.Sequential)]
    private unsafe struct DnsServiceInstance
    {
        public nint InstanceName;
        public nint HostName;
        public byte* Ip4Address; // IP4_ADDRESS*: 4 bytes, network order
        public byte* Ip6Address; // IP6_ADDRESS*: 16 bytes
        public ushort Port;
        public ushort Priority;
        public ushort Weight;
        public uint PropertyCount;
        public nint Keys;
        public nint Values;
        public uint InterfaceIndex;
    }

    private sealed unsafe class Resolution
    {
        private readonly TaskCompletionSource<DacpService?> _done = new(TaskCreationOptions.RunContinuationsAsynchronously);
        private readonly Lock _gate = new();
        private GCHandle _self;
        private DnsServiceResolveRequest* _request;
        private DnsServiceCancel* _cancel;
        private nint _name;
        private CancellationToken _token;
        private CancellationTokenRegistration _registration;
        private int _holders = 1; // the callback, plus each cancel call in progress
        private bool _answered;
        private bool _cancelled;

        public static Task<DacpService?> Start(string serviceName, CancellationToken cancellationToken)
        {
            var resolution = new Resolution { _token = cancellationToken };
            resolution.Begin(serviceName);
            return resolution._done.Task;
        }

        private void Begin(string serviceName)
        {
            _name = Marshal.StringToHGlobalUni(serviceName);
            _self = GCHandle.Alloc(this);
            _request = (DnsServiceResolveRequest*)NativeMemory.AllocZeroed((nuint)sizeof(DnsServiceResolveRequest));
            _cancel = (DnsServiceCancel*)NativeMemory.AllocZeroed((nuint)sizeof(DnsServiceCancel));
            _request->Version = DnsQueryRequestVersion1;
            _request->InterfaceIndex = 0; // every interface
            _request->QueryName = _name;
            _request->Callback = &OnComplete;
            _request->QueryContext = GCHandle.ToIntPtr(_self);
            var status = DnsServiceResolve(_request, _cancel);
            if (status != DnsRequestPending)
            {
                Free();
                _done.TrySetException(new InvalidOperationException($"DnsServiceResolve failed: {status}"));
                return;
            }
            var registration = _token.Register(static state => ((Resolution)state!).Cancel(), this);
            lock (_gate)
            {
                _registration = registration;
                if (_answered) _registration.Unregister();
            }
        }

        private void Cancel()
        {
            lock (_gate)
            {
                if (_answered || _cancelled) return;
                _cancelled = true;
                _holders++;
            }
            _done.TrySetCanceled(_token);
            DnsServiceResolveCancel(_cancel);
            Release();
        }

        private void Answer(uint status, nint instance)
        {
            DacpService? service = null;
            try
            {
                if (status == ErrorSuccess && instance != 0) service = Read((DnsServiceInstance*)instance);
            }
            finally
            {
                if (instance != 0) DnsServiceFreeInstance(instance);
            }
            lock (_gate)
            {
                _answered = true;
                _registration.Unregister();
            }
            _done.TrySetResult(service);
            Release();
        }

        private void Release()
        {
            lock (_gate)
            {
                if (--_holders > 0) return;
            }
            Free();
        }

        private static DacpService Read(DnsServiceInstance* instance)
        {
            var addresses = new List<IPAddress>();
            var index = (int)instance->InterfaceIndex;
            if (instance->Ip4Address is not null) addresses.Add(new IPAddress(new ReadOnlySpan<byte>(instance->Ip4Address, 4)));
            if (instance->Ip6Address is not null)
            {
                var bytes = new ReadOnlySpan<byte>(instance->Ip6Address, 16).ToArray();
                var ip6 = new IPAddress(bytes);
                if (!ip6.Equals(IPAddress.IPv6None)) addresses.Add(ip6.IsIPv6LinkLocal && index > 0 ? new IPAddress(bytes, index) : ip6);
            }
            return new DacpService(instance->Port, addresses, index);
        }

        private void Free()
        {
            if (_request is not null) NativeMemory.Free(_request);
            _request = null;
            if (_cancel is not null) NativeMemory.Free(_cancel);
            _cancel = null;
            if (_name != 0) Marshal.FreeHGlobal(_name);
            _name = 0;
            if (_self.IsAllocated) _self.Free();
        }

        [UnmanagedCallersOnly(CallConvs = [typeof(CallConvStdcall)])]
        private static void OnComplete(uint status, nint context, nint instance)
        {
            try
            {
                if (context != 0 && GCHandle.FromIntPtr(context).Target is Resolution resolution) resolution.Answer(status, instance);
            }
            catch
            {
                // Never let an exception cross back into dnsapi.
            }
        }
    }

    [LibraryImport("dnsapi.dll")]
    private static unsafe partial uint DnsServiceResolve(DnsServiceResolveRequest* request, DnsServiceCancel* cancel);

    [LibraryImport("dnsapi.dll")]
    private static unsafe partial uint DnsServiceResolveCancel(DnsServiceCancel* cancel);

    [LibraryImport("dnsapi.dll")]
    private static partial void DnsServiceFreeInstance(nint instance);
}
