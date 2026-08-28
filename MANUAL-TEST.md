# MacMixer manual acceptance test

This checklist is the live-system acceptance boundary for MacMixer. Automated tests use fake Core Audio backends and must not mute, reroute, record, or otherwise change a real user's audio.

Run this checklist only when you can safely interrupt playback. Record PASS, FAIL, or BLOCKED for every relevant row. A passing unit suite is not a substitute for these checks.

## Test record

```text
Date:
Tester:
Mac model / architecture:
macOS version:
MacMixer version or commit:
Output devices available:
```

## Preconditions

- Build from the repository root with `./Scripts/build-app.sh`.
- Keep the original Chrome user-data directory unchanged unless the optional migration test is being run.
- Do not attach audio recordings or browser profile data to a report.
- For call tests, use a safe test call or a local loopback/test account; do not disturb a real conversation.

## 1. Permission and first start

1. Open `build/MacMixer.app`.
2. Open the MacMixer speaker icon in the menu bar.
3. If permission is requested, allow MacMixer in **System Settings → Privacy & Security → Screen & System Audio Recording**.
4. Toggle the engine off and on, or use **Restart**, after granting access.

Expected:

- The popover reports `Engine running`.
- The output device name is visible.
- No driver, kernel extension, administrator password, or reboot is requested.

## 2. Single-app volume and mute

1. Play a continuous YouTube video in Google Chrome.
2. Open MacMixer and wait a few seconds; use **Refresh** once if needed.
3. Confirm a Google Chrome row with its app icon and name appears.
4. Set Chrome to `25%`, then `50%`, then `100%`.
5. Toggle Chrome mute on and off.

Expected:

- The Chrome row remains visible while audio is playing.
- The audible Chrome level follows the slider.
- Mute affects Chrome only.
- The engine stays running while the slider is dragged.

## 3. Silent call retention

1. Start a WhatsApp or other voice call using a safe test endpoint.
2. Open MacMixer and confirm the call application appears.
3. Stop speaking and wait through a period with no call PCM output.
4. Keep the call active and refresh the popover if it was already open.

Expected:

- The call application's row and saved volume remain visible while its input session remains active, even when the call is temporarily silent.
- If the application itself ends the audio session, disappearing is allowed and should be recorded as an observation rather than silently treated as a pass.

## 4. WhatsApp and Chrome isolation

1. Play Chrome audio and start WhatsApp audio or a safe test call.
2. Set Chrome to `25%` and WhatsApp to `70%`.
3. Mute and unmute WhatsApp.
4. Change Chrome again without changing WhatsApp.

Expected:

- Both rows show human-readable app names and icons.
- WhatsApp Helper is not exposed as a second user-facing row.
- Chrome and WhatsApp gain/mute changes remain independent.

## 5. Output-device matrix

For each available route, repeat a short Chrome volume test:

| Output | Engine starts | Chrome gain audible | No permanent silence | Notes |
| --- | --- | --- | --- | --- |
| Mac speakers |  |  |  |  |
| External headphones |  |  |  |  |
| Galaxy Buds2 or other Bluetooth |  |  |  |  |
| HDMI / external display |  |  |  |  |

Also observe a Bluetooth sample-rate or route change. A graph rebuild may briefly interrupt playback, but the engine must surface a clear status and must not leave the output permanently silent.

## 6. Restart, stop, and restore

1. With audio playing, use **Restart**.
2. Confirm the app returns and the engine can start again.
3. Use the engine toggle to stop it.
4. Play audio without MacMixer.
5. Start MacMixer again, play audio, and Force Quit it from Activity Monitor.
6. Play audio without MacMixer.

Expected:

- Normal stop restores the original macOS audio path.
- Force Quit does not leave the system permanently silent.
- If restoration fails, stop testing, record the exact output device and status, and do not repeatedly restart the graph.

## 7. Separate Chrome instances

Chrome's built-in Profile menu does not guarantee separate OS-level audio processes. To test independent Chrome rows, launch two instances with different data directories:

```bash
open -na "Google Chrome" --args --user-data-dir="$HOME/Library/Application Support/MacMixer/Chrome-Work"
open -na "Google Chrome" --args --user-data-dir="$HOME/Library/Application Support/MacMixer/Chrome-Personal"
```

1. Play audio in both instances.
2. Open MacMixer and press **Refresh** if necessary.
3. Confirm `Google Chrome · Chrome-Work` and `Google Chrome · Chrome-Personal` are separate rows.
4. Change one slider and verify the other instance does not change.

Do not reuse a running Chrome data directory. Close both test instances when finished.

## 8. Optional existing-profile migration

This test copies browser data and must be treated as sensitive. It is dry-run first.

1. Inspect the plan:

   ```bash
   swift run -c release MacMixerProbe --prepare-chrome
   ```

2. Quit Google Chrome completely.
3. Apply and launch the isolated copies:

   ```bash
   swift run -c release MacMixerProbe --prepare-chrome --apply --launch
   ```

Expected:

- One new isolated Chrome instance is launched per selected profile.
- Existing destinations are never overwritten.
- The original Chrome data directory is unchanged.
- MacMixer can show the isolated instances independently after audio starts.

Delete unused copies from `~/Library/Application Support/MacMixer/Chrome Instances` after the test.

## Result format

```text
Permission:
Engine start:
Chrome 25% / 50% / 100%:
Chrome mute:
WhatsApp visible:
WhatsApp silent-call retention:
WhatsApp Helper grouped:
Chrome and WhatsApp independent:
Output matrix:
Bluetooth / HDMI transition:
Normal stop restore:
Restart:
Force Quit restore:
Chrome isolated instances:
Optional profile migration:
Crackle / dropout:
Notes:
```
