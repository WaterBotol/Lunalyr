# The built-in AirPlay receiver

Lunalyr for Windows can receive AirPlay 2 audio. An iPhone, iPad or Mac chooses **Lunalyr** in its AirPlay list, and
Lunalyr plays the song through this PC (the phone goes quiet). It reads the song's title, artist, cover and position, and
shows the lyrics as it does for any other player. The owner asked for it on 29 Nov 2026 ("make a built in airplay
receiver"). AirPlay 2 was chosen over AirPlay 1 so that no Apple key is shipped. It is **off by default**.

**Status:** built and tested end to end over in-memory connections with fakes. **It has never run on real hardware**:
no iPhone has cast to it, no socket has been opened and nothing has been advertised on a network (see
[Never exercised](#never-exercised)).

## What it does

| Part | Where | What |
|---|---|---|
| Protocol | `src/Lunalyr.Core/AirPlay` | RTSP parsing, transient pair-setup (SRP-6a, PIN 3939), the encrypted control channel, `/info`, SETUP phases 1 and 2, anchors, flushes, DMAP metadata, `progress:` and artwork, and the receiver session that answers each request. It is transport-agnostic and has no Windows APIs. |
| Advertising | `Core/AirPlay/Advertising`, `Platform.Windows/AirPlay/DnsSdServiceAdvertiser.cs` | `_airplay._tcp` and `_raop._tcp` through Windows' own DNS-SD responder (`DnsServiceRegister`, Windows 10 1809+). The identity (device id, pi, psi, Ed25519 seed) is made once and kept in `<data folder>\AirPlay\identity.json`. |
| Sockets | `Platform.Windows/AirPlay/SocketAirPlayTransport.cs` | RTSP on TCP 7000 (or any free port when 7000 is taken), plus the event, buffered-audio and UDP realtime and control ports that SETUP asks for. Every accepted TCP connection has keepalive on (10 s idle, a probe every 5 s, 3 probes), so a phone that drops off Wi-Fi frees the receiver within about 25 s. |
| Audio | `AirPlayStreamPlayer.cs`, `AudioGraphAirPlayOutput.cs` | Decrypts packets with the stream's `shk` and plays AAC-LC (buffered, type 103) or ALAC (realtime, type 96) through an `AudioGraph` → `MediaStreamSource` → default output. `AudioGraph` creates no media session, so Lunalyr never sees its own sound as a GSMTC player. |
| Facade | `AirPlayReceiver.cs` | `Start`/`Stop` (Stop can take up to about 3 s), and `Current` plus `Changed`/`ReadTimeline`, which tell Now Playing what the sender is playing. |
| Now Playing | `Platform.Windows/NowPlaying/AirPlayMediaSession.cs`, `AirPlaySessionSource.cs` | While a sender is connected, it is one more media session (`Lunalyr.AirPlay`, shown as "AirPlay"). It takes no commands, so Lunalyr's play, skip and seek are off for it. A cover that arrives late or changes is read again. |
| App | `Shell/AppController.AirPlay.cs`, Settings, the tray | The controller owns the receiver. It starts it while the setting is on and stops it on a background queue. Player › AirPlay follows only the receiver. Karaoke switches Player to AirPlay while the receiver is on, with a how-to window. |

## Sources consulted

Only protocol facts were taken from these, written down first and then implemented in Lunalyr's own code and structure.
Nothing was translated.

- **shairport-sync** by Mike Brady (MIT-style licence): its AirPlay 2 RTSP handling, feature bits, SETUP plists,
  buffered-audio framing and DMAP/progress handling.
- **shairport-sync's `pair_ap` folder** (MIT/BSD, ejurgensen): the transient pair-setup and the encrypted channel's
  key derivation and framing.

**No GPL project was opened**: not owntone/forked-daapd, UxPlay, RPiPlay, playfair or airplay2-receiver.

## Decided limits

- **No FairPlay.** shairport-sync answers `POST /fp-setup` with byte replies captured from Apple devices. We ship none
  of them: feature bit 14 (FairPlay authentication) is off, and `/fp-setup` gets 501. If an iPhone won't connect
  because of this, that is the owner's call later.
- **No PTP clock.** Ports 319 and 320 are not bound. With a single receiver, buffered audio plays as it is anchored
  (rate 1 means start now), and the lyric position comes from the stream's own RTP timestamps.
- **Transient pairing only**, PIN 3939. Pair-verify and HomeKit (Home app) pairing get 470.
- **Metadata over DMAP, `progress:` and artwork** (feature bits 15, 16 and 17), not plist metadata (bit 50).
  Advertised features: bits 9, 11, 15–20, 30, 38, 40, 41, 46, 47 and 48.
- **One sender at a time.** A second sender's SETUP gets 453 while the first holds the receiver. A phone's
  remote-control-only connection never takes the slot.
- **Off by default.** It never starts in tests, and never with `--no-playback`, `--demo` or `--no-network`.

## Settings keys

| Key | Default | Meaning |
|---|---|---|
| `airPlayReceiver` | `false` | Settings › General › Music › Receive AirPlay. A failed start shows a short note under the switch ("Couldn't start AirPlay: …"). |
| `player` = `airPlay` | — | Player › AirPlay: follow only the receiver's sender. Always offered, last in the list. |
| `karaokePlayerBefore` | absent | The player chosen before Karaoke switched to AirPlay. It is put back when Karaoke goes off if Player is still AirPlay. |
| `karaokeGuideHidden` | `false` | "Don't show this again" on the Karaoke how-to. |

`docs/APP-SHELL.md` lists them with the other keys.

## Never exercised

None of the following has happened yet. The owner's first real cast is the first test.

- An iPhone, iPad or Mac finding, pairing with and streaming to the receiver. Whether iOS accepts a receiver without
  the FairPlay step is unknown.
- Real sockets (TCP 7000, the ephemeral ports, UDP), keepalive timing, and the Windows firewall prompt.
- Publishing through `DnsServiceRegister` on a real network, and its answers.
- `AudioGraph` decoding real AAC-LC from a sender, and its latency. ALAC (realtime streams) is wired, but Windows' ALAC
  decoder configuration is unverified (a `TODO(realtime)` in `AudioGraphAirPlayOutput.cs`).
- How the lyric clock behaves during a real sender's start-up latency (the position comes from what leaves the
  speakers, and the song clock interpolates between events).
- The Settings switch, its note, the tray rows and the Karaoke how-to window, seen live.

## If it doesn't work

Everything is in the log, under the `player` category: `%LOCALAPPDATA%\Lunalyr\Logs\lunalyr-<date>.log` (or under
`--data`). Search for `AirPlay:`. No key, `shk`, SRP value, shared secret, proof, audio bytes or phone name is ever
written.

1. **Lunalyr isn't listed on the iPhone** → Bonjour or the firewall.
   - Look for `receiver listening on port 7000` (or `port 7000 is taken; using any free port`).
   - Look for `DNS-SD registered Lunalyr._airplay._tcp.local (status 0)` and the same for `_raop._tcp`. A
     `DNS-SD could not be registered … status N` line names the error code.
   - No `RTSP connection from … accepted` line ever: the phone never reached us. Check that Windows' firewall allowed
     Lunalyr on this network (Private), and that the PC and the phone are on the same Wi-Fi.
2. **Listed, but it won't connect** → most likely the missing FairPlay step.
   - Look for `POST /fp-setup → 501 (FairPlay isn't supported)` followed by `RTSP connection … closed`.
   - Also check pairing: `POST /pair-setup → 470 (pair-setup refused: not a transient pairing …)` means the phone asked
     for HomeKit pairing, and `pair-setup authentication failed` means the PIN or proof didn't match.
   - `→ 453 (… busy: another sender holds the receiver)` means another device is already casting.
3. **Connects, but no sound** → the AudioGraph path, or the missing PTP clock.
   - Look for `SETUP phase 2: buffered (103), ct 4, sr 44100, spf 1024`, `buffered audio connection from …`,
     `first buffered audio packet opened` and `anchor rate 1 (play)`.
   - `N buffered audio packets failed to decrypt so far` means the audio key doesn't open the packets.
   - Errors such as `could not create the audio graph`, `could not open the audio device` or
     `the decoder refused the stream` come from AudioGraph. `audio graph ready … latency` and `decoder node open`
     mean it was built.
   - No anchor, or only a pause anchor, while the phone shows it playing: it may expect PTP timing, which we don't
     answer.
4. **Sound, but no lyrics** → the sender gives no position.
   - Look for `metadata "<title>" by <artist>`. If it is missing, the phone sent no song details.
   - `the first progress line for this song came` means a position arrived.
   - A warning that `"<title>" has played 10 s with metadata but no progress line` is this case: without `progress:`
     the lyrics have nothing to follow.
