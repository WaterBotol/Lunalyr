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
| Remote control | `Core/AirPlay/Remote/DacpRemote.cs`, `Platform.Windows/AirPlay/DacpRemoteControl.cs`, `DnsSdDacpServiceResolver.cs`, `HttpDacpClient.cs` | The sender's DACP remote control: play, pause, next, previous and seek sent back to the iPhone (see [Remote control (DACP)](#remote-control-dacp)). |
| Now Playing | `Platform.Windows/NowPlaying/AirPlayMediaSession.cs`, `AirPlaySessionSource.cs` | While a sender is connected, it is one more media session (`Lunalyr.AirPlay`, shown as "AirPlay"). Until the sender gives its remote control, it takes no command and Lunalyr's play, skip and seek are off for it ("Control AirPlay on the iPhone or iPad playing it"); after that they reach the iPhone. A cover that arrives late or changes is read again. |
| App | `Shell/AppController.AirPlay.cs`, Settings, the tray | The controller owns the receiver. It starts it while the setting is on and stops it on a background queue. Player › AirPlay follows only the receiver. Karaoke switches Player to AirPlay while the receiver is on, with a how-to window. |

## Sources consulted

Only protocol facts were taken from these, written down first and then implemented in Lunalyr's own code and structure.
Nothing was translated.

- **shairport-sync** by Mike Brady (MIT-style licence): its AirPlay 2 RTSP handling, feature bits, SETUP plists,
  buffered-audio framing and DMAP/progress handling.
- **shairport-sync's `pair_ap` folder** (MIT/BSD, ejurgensen): the transient pair-setup and the encrypted channel's
  key derivation and framing.
- **shairport-sync's `dacp.c` and `rtsp.c`** (MIT-style): the DACP-ID and Active-Remote headers, the
  `iTunes_Ctrl_<DACP-ID>._dacp._tcp` service, and the `/ctrl-int/1/` commands. Which requests carry the headers was
  checked in `rtsp.c` (`GET /info` and the AirPlay 2 SETUP); the rest are protocol facts, written down and implemented
  in Lunalyr's own structure. No code was copied.

**No GPL project was opened**: not owntone/forked-daapd, UxPlay, RPiPlay, playfair or airplay2-receiver.

The one exception to "nothing was translated" is data, not code: the FairPlay replies below are copied byte for byte
from shairport-sync's `rtsp.c` (`handle_fp_setup`), with its MIT notice in `src/Lunalyr.Core/AirPlay/Pairing/FairPlaySetup.cs`.

## FairPlay setup (owner's decision, 29 Nov 2026)

The first live test (an iPhone on iOS 27.2.1) found and paired with the receiver, then hung up: with feature bit 14
(FairPlay authentication) off it closed the connection straight after pair-setup; with bit 14 on it sent an encrypted
`POST /fp-setup` (which we decrypted correctly), and hung up when that got 501. iOS won't stream without it.

We don't implement FairPlay. Like shairport-sync, we answer its two setup messages with fixed replies that were
recorded from a real Apple device: the first message (sequence 1) gets one of four 142-byte replies picked by its mode
byte (byte 14); the second (sequence 3) gets a 12-byte header followed by the last 20 bytes it sent. Nothing
FairPlay-encrypted is ever decrypted: AirPlay 2 audio is keyed by `shk` from SETUP. The owner chose to ship these bytes
knowing they come from an Apple device (a legal grey area like the AirPort Express key in classic AirPlay).

## Remote control (DACP)

The owner chose this on 7 Dec 2026 ("AirPlay pause: Add it"): Karaoke's pause after each song, and Lunalyr's own play,
pause and skip, must reach the iPhone that is casting.

1. **Headers.** Any RTSP request may carry `DACP-ID` (up to 16 hex digits) and `Active-Remote` (a 32-bit number);
   shairport-sync reads them on `GET /info` and on the AirPlay 2 stream SETUP. The session keeps the latest of each
   for its connection. Once it holds the receiver it reports the pair
   (`AirPlayRemoteControlChanged`), after the request that made it known or changed it. A refused sender, or a
   remote-control-only connection (which never takes the slot), reports nothing. The pair is on the sender snapshot
   (`RemoteControl`, `HasRemoteControl`) until the sender leaves. `DacpRemote.ToString` never shows Active-Remote.
2. **Finding the service.** Nothing is looked up when the headers arrive. The first command resolves
   `iTunes_Ctrl_<DACP-ID>._dacp._tcp.local` with Windows' DNS-SD (`DnsServiceResolve` by name; no
   `DnsServiceBrowse`, since the name is known), within 3 s. A found service is kept for that sender. Commands waiting
   at the same time share one lookup. A failed or timed-out command forgets the service, so the next one looks it up
   again. A sender leaving (whole teardown, connection closed, `Stop`) cancels a lookup under way and forgets it.
3. **Commands.** `GET /ctrl-int/1/<command>` with `Active-Remote: <value>`: `play`, `pause`, `playpause`, `nextitem`,
   `previtem`, and seek as `setproperty?dacp.playingtime=<ms>`. The connection goes first to the address the sender's
   RTSP connection came from (with its IPv6 scope, for link-local), on the resolved port, then to Bonjour's addresses
   (IPv4 first; an address that doesn't answer gets at most 1 s while others are left). 204 or 200 counts as taken.
   Anything else, or no answer within 2 s, is false. HttpClient runs with no proxy, no redirects and no cookies, and
   closes each connection, so a `nextitem` is never re-sent on a stale one. The first command to a sender can take up
   to 3 s (lookup) plus 2 s (command); later ones only the command.
4. **Who sends.** Only `AirPlayMediaSession`'s `Try…` methods, which only the UI (a click or a key) and Karaoke's
   song-end pause call, the same rule as every `IMediaSession`. The `PlaybackGuard` is asked first. Nothing is sent at
   start-up, from background logic, from diagnostics or from tests (the tests use fakes for DNS-SD and HTTP).
5. **What the UI shows.** With a remote control known, the session enables Play, Pause, Next, Previous and Seek.
   PlayerCapabilities turns those on. Play and pause are sent as such: the toggle isn't offered, so a pause stays a
   pause even when Lunalyr's play state is a moment behind. Rate, shuffle and repeat keep the help line. Before the
   remote control is known everything stays off, with "Control AirPlay on the iPhone or iPad playing it".

## Decided limits

- **FairPlay is answered with fixed replies** (above); feature bit 14 is on. Anything that isn't one of the two setup
  messages gets 400.
- **No PTP clock.** Ports 319 and 320 are not bound. With a single receiver, buffered audio plays as it is anchored
  (rate 1 means start now), and the lyric position comes from the stream's own RTP timestamps.
- **Transient pairing only**, PIN 3939. Pair-verify and HomeKit (Home app) pairing get 470.
- **Metadata over DMAP, `progress:` and artwork** (feature bits 15, 16 and 17), not plist metadata (bit 50).
  Advertised features: bits 9, 11, 14–20, 30, 38, 40, 41, 46, 47 and 48.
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

Seen live on 29 Nov 2026 (iPhone, iOS 27.2.1): Bonjour publishing (both services, status 0), the phone listing
"Lunalyr", TCP 7000 over IPv6 link-local, `GET /info`, transient pair-setup, and the encrypted channel (the phone's
encrypted `/fp-setup` decrypted). Not yet seen:

- **DACP, all of it.** Built 7 Dec 2026 and tested only with fakes. It is not known:
  - whether an iOS AirPlay 2 sender sends `DACP-ID` and `Active-Remote` to this receiver at all, and on which
    connection (if they come only on a remote-control-only connection, they are never reported);
  - whether it publishes `_dacp._tcp` where Windows' DNS-SD finds it;
  - whether its remote control accepts our commands (seek in particular).

  `DnsSdDacpServiceResolver` and `HttpDacpClient` have never run: no name has been resolved and no command sent.

- Whether the fixed FairPlay replies get the phone past `/fp-setup`, and everything after it (SETUP, streaming).
- The other sockets (event, data and control ports, UDP), keepalive timing.
- `AudioGraph` decoding real AAC-LC from a sender, and its latency. ALAC (realtime streams) is wired, but Windows' ALAC
  decoder configuration is unverified (a `TODO(realtime)` in `AudioGraphAirPlayOutput.cs`).
- How the lyric clock behaves during a real sender's start-up latency (the position comes from what leaves the
  speakers, and the song clock interpolates between events).
- The Settings switch, its note, the tray rows and the Karaoke how-to window, seen live.

## If it doesn't work

Everything is in the log, under the `player` category: `%LOCALAPPDATA%\Lunalyr\Logs\lunalyr-<date>.log` (or under
`--data`). Search for `AirPlay:`. No key, `shk`, SRP value, shared secret, proof, Active-Remote value, audio bytes or
phone name (nor the phone's Bonjour host name) is ever written.

1. **Lunalyr isn't listed on the iPhone** → Bonjour or the firewall.
   - Look for `receiver listening on port 7000` (or `port 7000 is taken; using any free port`).
   - Look for `DNS-SD registered Lunalyr._airplay._tcp.local (status 0)` and the same for `_raop._tcp`. A
     `DNS-SD could not be registered … status N` line names the error code.
   - No `RTSP connection from … accepted` line ever: the phone never reached us. Check that Windows' firewall allowed
     Lunalyr on this network (Private), and that the PC and the phone are on the same Wi-Fi.
2. **Listed, but it won't connect** ("Unable to connect" on the phone).
   - Each connection's end is logged: `… closed its side (N bytes after pairing)` means the phone hung up;
     `… ended: <exception>` names an error on our side.
   - Look for `POST /fp-setup → 200 (FairPlay setup step 1 answered)` and `step 2 answered`. If the phone hangs up after
     those, it didn't accept the fixed replies; `→ 400 (FairPlay setup message not recognised)` means it sent a setup
     message we don't know.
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
4. **Lunalyr's pause, skip or seek don't reach the iPhone** → DACP.
   - Look for `the sender's remote control is known (DACP-ID …)`. Without it, the buttons stay off with the help line.
     Each request line shows which remote-control headers came with it, never their values: `GET /info
     [DACP-ID, Active-Remote] → 200`. No such mark on any line: the phone never sent them. Marks only on a connection
     whose SETUP says `remote control only`: they came where they are deliberately not used (that connection never
     holds the receiver). `[DACP-ID, Active-Remote: unusable]`: the DACP-ID wasn't hex or Active-Remote wasn't a
     32-bit number.
   - The first command logs `DNS-SD resolved iTunes_Ctrl_… : port N, K addresses`. `DNS-SD did not find … within 3 s`,
     `found no usable …` or `could not resolve …` mean Bonjour didn't find the phone's remote control.
   - Each command logs `DACP pause → 204 (port N)`. A status with `(not taken)` means the phone refused it (403: its
     Active-Remote didn't match). `got no answer within 2 s` or `failed (port N): …` mean it couldn't be reached (the
     firewall, or another network).
   - `not sent: the sender gave no remote control` means the button was pressed before the headers came.
5. **Sound, but no lyrics** → the sender gives no position.
   - Look for `metadata "<title>" by <artist>`. If it is missing, the phone sent no song details.
   - `the first progress line for this song came` means a position arrived.
   - A warning that `"<title>" has played 10 s with metadata but no progress line` is this case: without `progress:`
     the lyrics have nothing to follow.
