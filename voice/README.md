# Voice engine (1:1 Zalo calls)

Runs next to the app, started by `VoiceCallBridge` (src/core/voice). Speaks JSON lines over
`<appdata>/data/zaloone-engine.sock`.

- `callcore.py` – call signalling state machine (Zalo "voip" control frames)
- `phone_engine.py` – process entry, socket server, ties signalling, media and alerts together
- `relaymedia.py` / `q10media.py` / `videowire.py` – UDP media, Opus, QNX audio, H.264 packetizer
- `root_alerts.py` – system call popup + ringtone (needs libbps system dialogs)
- `session_probe` – native helper that signs/sends call API requests using the app's saved session
  (`imei`, `secretKey`, `cookies` from `BerryLife/Zalo10.conf`)

Incoming calls: the engine plays the ringtone, and the *C++ side* shows the system Accept / Decline dialog
(`CallAlertDialog`, `bb::platform::NotificationDialog`, with a `bb::system::SystemDialog` fallback). The UI sends the
engine `{"action":"native_ui","enabled":true}` as its first frame, which turns off the engine's own libbps popup and its
auto-open of the app (a Python grandchild is not an app the OS accepts dialogs/invokes from).

- App in front: the call screen (CallScreen.qml) shows; no dialog.
- App minimized / screen off / locked (UI running): `VoiceCallBridge` shows the dialog. *Accept* sends `answer` and its
  OS-side invoke (OPEN on `com.BerryLife.Zalo10.invoke`, data `zalo10:call`) brings the app to the front. *Decline* sends
  `hangup` (the engine tells Zalo "declined") and the app stays where it is.
- App closed: Zalo10Headless (`CallEngineHost`) holds the WebSocket, so it starts this engine itself, shows the same
  dialog and talks to the engine over the same socket. *Accept* answers in the engine (a voice call is up at once, with no
  UI) and the dialog button's invoke starts the app, which attaches to the running engine
  (`VoiceCallBridge::attachIfRunning()`) and shows the call screen. *Decline* only sends `hangup`; the app is not started.
  For a video call the app is needed for the camera/pictures: it is started the same way and takes over once it is up
  (until then the call is audio only). The headless client sends `{"action":"video_rx","enabled":false}` so the engine does
  not stream received video to it.
- The engine serves one client at a time (the newest wins): when the UI starts, the service lets go; when the UI goes away
  during a call, the service reconnects.
- If the engine cannot be started (no `/usr/bin/python3.2`, engine files missing), the service falls back to launching the
  app with the call frame (`zalo10:call|<json>`), as before.

Requirements (inherited from the reference build): Python 3.2 at /usr/bin/python3.2 and a device
that lets the app run it with audio access (rooted Q10 in the reference). Video calls use `libq10video`/`libq10camera` in the UI process (VideoCallMedia).

## Audio tuning (optional)

Create `<appdata>/data/voice-tuning.json` on the device; it is read at the start of each call.
Every key is optional:

```json
{"dsp": true, "mic_gain": "auto", "mic_target": 1800, "mic_max_gain": 8,
 "far_max_gain": 6, "ns_db": -10, "cushion": 3, "gate": 120, "play_gain": 1.0, "audio_type": 4}
```

- `mic_gain`: `"auto"` (default; AGC toward `mic_target` RMS, capped at `mic_max_gain`, and at `far_max_gain`
  while the far end is audible, when it also never rises so residual echo is not amplified; clip-safe)
  or a fixed multiplier (0.1-16).
- `dsp`: `true` (default) runs the echo canceller/noise suppressor but uses its output only while the far
  end is audible (echo is possible) and uses the raw microphone otherwise; `false` never uses it;
  `"always"` is the previous behaviour (always on).
- `cushion`: how many silent frames (0-4, default 3) the speaker queue may add when the audio stack reports
  it ran dry ("Auto-filling the buffer"); 0 disables the adaptation. The engine reads those warnings from
  its own stderr (still forwarded unchanged to the app log).
- `ns_db`: noise suppression depth in dB (-30..-1) applied to the stock voice processor, which ships at -18;
  `"stock"` leaves it alone. Reported as `cfg_ns` / `ns_applied` in the call counters.
- `play_gain`: software gain for received audio (0.1-8).
- `audio_type`: audio-manager type passed to the PCM open (default 4, the stock value); changes the
  output route. Experimental.

When a call ends the app log prints `[Voice] media: ...` with counters:

- Receive: `received_audio_packets`, `concealed_frames` (frames invented for lost packets; should be a
  small fraction of received), `late_packets`, `resyncs`, `skips` (latency cap), `play_wait` (20 ms
  steps spent waiting because the sender paused), `play_voice_frames` / `play_voice_rms` (received frames
  that actually carry speech; 0 means nothing audible was decoded), `play_silence`, `play_full`.
- Send: `sent_audio_packets`, `mic_speech_frames`, `mic_raw_speech_rms` (mic before DSP, speech only),
  `mic_sent_speech_rms` (what was sent), `mic_gain_x100`, `mic_raw_peak`, `mic_dsp_muted` (speech frames
  the echo canceller removed).
- Device: `play_xruns`, `cap_xruns`. Config actually used: `cfg_*`.
- Loop timing (to find what stalls the engine and starves the speaker): `gap_gt40/gap_gt60/gap_gt100`
  count loop iterations that ran later than 40/60/100 ms, `gap_max` is the worst in ms, and
  `slow_<part>` / `max_<part>` count and bound sections slower than 30 ms (`cap` mic read, `enc`
  DSP+encode+send, `play` decode+speaker, `udp`, `tick`, `alert`).
- `mic_dsp_frames`: frames where the echo canceller output was (partly) used.
- Speaker-queue adaptation: `dev_autofill` / `dev_discard` / `dev_first` count the audio stack's warnings
  ("Auto-filling the buffer", "Had to discard a playback frame", "discarded first playback frame"), and
  `cush_total` is how many silent frames were added in response. If `dev_autofill` stays high with
  `cush_total` at its cap, the underruns are not caused by queue depth.

## Call log fields added for diagnosis (Z90)

`zaloone_call.log` lines end with `devt=<ms> slow=<sections> drops=<reasons> engine=...`:

- `devt`: speaker queue target in ms. 60 normally; grows by 20 ms (up to 180) after an engine loop stall over 45 ms
  and shrinks back after 15 quiet seconds.
- `slow`: sections of the engine loop that took 30 ms or more since the last line, as `name:count/worst_ms`
  (`audio_tick`, `video_tick`, `udp_rx`, `tick`, `alert`, `remote_video`, `in_<action>`, e.g. `in_video_frame`).
  This says which part stalls the loop when `tick_max_ms` is high.
- `drops`: every refused incoming audio packet by reason and size class (`short`, `tag`, `pt`, `ssrc`, `replay`).
  `zalo_diag.txt` also gets the hex of the first odd packets, samples at drop 25/100/every 400, and `tx first ...`
  with the header of our first outgoing packet and the average Opus bytes we send (`tx_avg=<avg>/<packets>`).
- When the SRTP tag fails, the last 30 bytes and the base64-decoded form of the session id are tried as voice keys
  too (kept only if a packet authenticates).

## Plain RTP when the other side answers srtpMode 0 (Z91)

On a call we place, the answer's `extendData.srtpMode` can be `0`. The other side then sends **plain RTP**: a 12-byte
header followed directly by the Opus frame (first payload byte `0x48`, identical silence frames repeating), no
encryption and no 10-byte tag. Treating that as SRTP refused every packet (`short`/`tag` drops, `rx=0`) and our own
SRTP packets were decoded as garbage by the other side, so neither side heard anything.

- `callcore.srtp_mode_from()` reads the mode from the answer (as caller) or the request (as callee) and sets
  `plain_rtp`; as callee we answer with the same `srtpMode`.
- `q10media.PlainRTP` has the SRTP interface (protect/unprotect, replay window) without crypto and without the RTP
  header extension; used for audio and video, both ways. The call log line shows `rtp=plain` or `rtp=srtp`.
- Safety net: if the signalling did not say so, 6 consecutive packets of the right SSRC with the same first payload
  byte switch the call to plain RTP (`zalo_diag.txt`: `rtp: plain, no SRTP (detected from the packets)`).

## Incoming call that never rings (Z92)

A request that the engine refuses now leaves a line in `zalo_diag.txt` (`request ignored: ...` with the reason:
call already running, id already ended, callType, short session, bad ids, or a `ts` older than 60 s), and so does any
frame for a call we do not know (`ignored cancel/answer: no call in progress`). In the app log, the WebSocket
dispatcher prints `[WS] unhandled frame cmd=.. sub=..` for every command it does not know, `[WS] 601 without
controls` for an envelope that decoded to nothing, and `[WS] 601 control not handled: act_type=..` for a control
that is not voip/group/file_done/syncmsgmb.
