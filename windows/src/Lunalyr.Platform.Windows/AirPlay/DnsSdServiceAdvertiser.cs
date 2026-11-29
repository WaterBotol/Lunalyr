// Windows' built-in DNS-SD responder (dnsapi.dll, Windows 10 1809+): DnsServiceConstructInstance builds the instance,
// DnsServiceRegister publishes it and DnsServiceDeRegister withdraws it, both completing through a callback. Layouts
// follow windns.h (SDK 10.0.26100.0). The request, the instance and the callback's GCHandle stay alive until the
// withdrawal's callback has run; if it never comes they are leaked rather than freed under dnsapi's feet.
// Not exercised by tests (it would publish on the real network); only AirPlayReceiver.Start creates one.

using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using Lunalyr.Core.Logging;

namespace Lunalyr.Platform.AirPlay;

/// <summary>Publishes services through Windows' own mDNS responder.</summary>
public sealed partial class DnsSdServiceAdvertiser(Logger? logger = null) : IServiceAdvertiser
{
    private const uint DnsQueryRequestVersion1 = 1;
    private const uint DnsRequestPending = 9506;
    private const uint ErrorSuccess = 0;
    private static readonly TimeSpan CallbackWait = TimeSpan.FromSeconds(2);

    private readonly CategoryLogger _log = (logger ?? Logger.Null).Player;
    private readonly Lock _gate = new();
    private readonly List<Registration> _live = [];

    public IDisposable Register(DnsServiceDescription service)
    {
        ArgumentNullException.ThrowIfNull(service);
        var registration = Registration.Start(service, _log);
        lock (_gate) _live.Add(registration);
        registration.Ended += () =>
        {
            lock (_gate) _live.Remove(registration);
        };
        return registration;
    }

    public void Dispose()
    {
        Registration[] live;
        lock (_gate) live = [.. _live];
        foreach (var registration in live) registration.Dispose();
    }

    [StructLayout(LayoutKind.Sequential)]
    private unsafe struct DnsServiceRegisterRequest
    {
        public uint Version;
        public uint InterfaceIndex;
        public nint ServiceInstance;
        public delegate* unmanaged[Stdcall]<uint, nint, nint, void> Callback;
        public nint QueryContext;
        public nint Credentials;
        public int UnicastEnabled;
    }

    private sealed unsafe class Registration : IDisposable
    {
        private readonly DnsServiceDescription _service;
        private readonly CategoryLogger _log;
        private readonly SemaphoreSlim _answers = new(0);
        private readonly Lock _gate = new();
        private GCHandle _self;
        private DnsServiceRegisterRequest* _request;
        private nint _instance;
        private bool _disposed;

        private Registration(DnsServiceDescription service, CategoryLogger log)
        {
            _service = service;
            _log = log;
        }

        public event Action? Ended;

        public static Registration Start(DnsServiceDescription service, CategoryLogger log)
        {
            var registration = new Registration(service, log);
            registration.Begin();
            return registration;
        }

        private void Begin()
        {
            _instance = Construct(_service);
            if (_instance == 0) throw new InvalidOperationException("DnsServiceConstructInstance failed for " + _service.FullName);
            _self = GCHandle.Alloc(this);
            _request = (DnsServiceRegisterRequest*)NativeMemory.AllocZeroed((nuint)sizeof(DnsServiceRegisterRequest));
            _request->Version = DnsQueryRequestVersion1;
            _request->InterfaceIndex = 0; // every interface
            _request->ServiceInstance = _instance;
            _request->Callback = &OnComplete;
            _request->QueryContext = GCHandle.ToIntPtr(_self);
            var status = DnsServiceRegister(_request, null);
            if (status != DnsRequestPending)
            {
                Free();
                throw new InvalidOperationException($"DnsServiceRegister failed for {_service.FullName}: {status}");
            }
            _log.Info($"AirPlay: asked DNS-SD to advertise {_service.FullName} on port {_service.Port} (pending)");
        }

        public void Dispose()
        {
            lock (_gate)
            {
                if (_disposed) return;
                _disposed = true;
            }
            try
            {
                // Each request answers once through the callback. Memory is freed only once both the registration and the
                // withdrawal have answered; a late answer could otherwise land on freed memory.
                var registered = _answers.Wait(CallbackWait);
                if (!registered) _log.Warn($"AirPlay: no registration answer for {_service.FullName}");
                var status = DnsServiceDeRegister(_request, null);
                if (status != DnsRequestPending) _log.Warn($"AirPlay: DnsServiceDeRegister failed for {_service.FullName}: {status}");
                var withdrawn = status != DnsRequestPending || _answers.Wait(CallbackWait);
                if (registered && withdrawn) Free();
                else _log.Warn($"AirPlay: DNS-SD did not answer for {_service.FullName}; leaving its memory to dnsapi");
            }
            finally
            {
                Ended?.Invoke();
            }
        }

        private void Free()
        {
            if (_instance != 0) DnsServiceFreeInstance(_instance);
            _instance = 0;
            if (_request is not null) NativeMemory.Free(_request);
            _request = null;
            if (_self.IsAllocated) _self.Free();
            _answers.Dispose();
        }

        // The first answer is the registration's, the second the withdrawal's; each is logged with its status
        // (0 = done; anything else is a Win32 / DNS error code, e.g. 9551 DNS_ERROR_... from windns.h).
        private void Complete(uint status)
        {
            var withdrawal = Interlocked.Increment(ref _answered) > 1;
            var what = withdrawal ? "withdrawn" : "registered";
            if (status == ErrorSuccess) _log.Info($"AirPlay: DNS-SD {what} {_service.FullName} (status 0)");
            else _log.Warn($"AirPlay: DNS-SD could not be {what} for {_service.FullName}: status {status}");
            _answers.Release();
        }

        private int _answered;

        // The pInstance dnsapi passes back is not freed: windns.h doesn't say who owns it, and a leak of a few bytes
        // per (re)registration is safer than a double free.
        [UnmanagedCallersOnly(CallConvs = [typeof(CallConvStdcall)])]
        private static void OnComplete(uint status, nint context, nint instance)
        {
            try
            {
                if (context != 0 && GCHandle.FromIntPtr(context).Target is Registration registration) registration.Complete(status);
            }
            catch
            {
                // Never let an exception cross back into dnsapi.
            }
        }

        private static nint Construct(DnsServiceDescription service)
        {
            var count = service.Txt.Count;
            var keys = new nint[count];
            var values = new nint[count];
            try
            {
                for (var i = 0; i < count; i++)
                {
                    keys[i] = Marshal.StringToHGlobalUni(service.Txt[i].Key);
                    values[i] = Marshal.StringToHGlobalUni(service.Txt[i].Value);
                }
                fixed (nint* keyPointers = keys)
                fixed (nint* valuePointers = values)
                {
                    return DnsServiceConstructInstance(service.FullName, service.HostName, null, null, (ushort)service.Port, 0, 0,
                        (uint)count, keyPointers, valuePointers);
                }
            }
            finally
            {
                foreach (var key in keys) Marshal.FreeHGlobal(key);
                foreach (var value in values) Marshal.FreeHGlobal(value);
            }
        }
    }

    [LibraryImport("dnsapi.dll", StringMarshalling = StringMarshalling.Utf16)]
    private static unsafe partial nint DnsServiceConstructInstance(string serviceName, string hostName, uint* ip4, void* ip6,
        ushort port, ushort priority, ushort weight, uint propertyCount, nint* keys, nint* values);

    [LibraryImport("dnsapi.dll")]
    private static partial void DnsServiceFreeInstance(nint instance);

    [LibraryImport("dnsapi.dll")]
    private static unsafe partial uint DnsServiceRegister(DnsServiceRegisterRequest* request, void* cancel);

    [LibraryImport("dnsapi.dll")]
    private static unsafe partial uint DnsServiceDeRegister(DnsServiceRegisterRequest* request, void* cancel);
}
