# Sorivalo

**A free music visualizer for Mac** · macOS 14.2 or later · Apple silicon and Intel · By Rishit Chugh

Play a song in Apple Music or Spotify, or open your own music folder. Sorivalo pulls colors from the album cover, animates the lyrics and lets the beat move everything from a ripple at the edge of your screen to a full-screen Tesla coil.

[Watch the demo](Review/Previews/Sorivalo.mp4) · [Browse the styles](Styles.png) · [Quick Start guide](Quick%20Start.txt) · [Build from source](#build-from-source)

![Sorivalo’s silent preview showing the word “horizon” beside a glowing Ferrofluid shape, with Coastline waves below the album artwork](Preview.png)

## Play your first song

1. Open the DMG or unzip the app ZIP, then drag **Sorivalo** to **Applications**. If you have the source code, [build the app](#build-from-source).
2. Open Sorivalo. Pick your styles and colors, or skip those steps to start with **Words**, **Coastline** and **Ferrofluid**.
3. Choose a music source. For Music or Spotify, allow Sorivalo to control the selected player when macOS asks. This lets it read the current song and position, pause playback and skip tracks. Switch sources later in the **Playback** menu.

| Source | How to start | Access needed |
| --- | --- | --- |
| Apple Music | Play a song in the Music app on this Mac. | Automation for Music |
| Spotify | Sign in and play a song in the Spotify desktop app. The web player is unsupported. | Automation for Spotify |
| Local library | Choose **File → Add Music Folder**, then click a song. | Access to the files you select |
| Preview | Choose **Playback → Silent Preview** to try the visuals with a simulated beat. | None |

**Try it offline.** Press **⌘L** and open [First Light.mp3](Samples/First%20Light.mp3) from the Samples folder. Keep [First Light.lrc](Samples/First%20Light.lrc) beside it. This 12-second instrumental comes with a short poem timed to the music. Choose **View → Lyrics → Constellation** to watch each word join the pattern.

> This development build uses a local signature and has no Apple notarization. [Gatekeeper](https://developer.apple.com/macos/distribution/) may block a downloaded copy. Only run software you trust.

## Take a 24-second tour

Play a favorite song, then press **⌘5** in Sorivalo. Six combinations of lyrics, lights and 3D scenes run over your music. Your own settings return at the end. Press **⌘5** again to stop early. Disabled effects stay off.

Try Tame Impala’s [Borderline](https://music.apple.com/in/song/1497230972) or [Let It Happen](https://music.apple.com/in/song/1440838060) in the Music app. The [video walkthrough](Review/Previews/Sorivalo.mp4) uses those track names with original demo audio, artwork and text.

## Make it yours

Use **Lyrics**, **Lights** and **3D** in the player to mix 17 lyric styles, 11 edge effects and 7 scenes. Move the pointer to bring the controls back.

| Try this | Choose in the player | What you'll see |
| --- | --- | --- |
| Follow a verse | **Messages** + **Pulse** | A new bubble pushes the previous line up so you can still read it. |
| Follow individual words | **Drift** + **DJ Bars** | In a large window, words land near the last one as the bars move above and below. |
| Fill the screen | **Tesla Coil** and **Full screen visualizer** in the 3D menu | Branching arcs reach toward the edges. Switch to **Lava** for a slower flow. |

Press **⌘,** to open Settings. Changes apply as you listen.

- **Visuals** lets you blur the cover, use a black background or pick three custom colors with the macOS color wheel or hex codes. Shuffle lyrics, lights and 3D independently on each song change. Effects set to Off stay off.
- **Lyrics** lets you hide the supporting line in word styles. Pick Lift, Drag, Split, Pop or Shuffle for the transitions between words.
- **Audio** controls sensitivity and how quickly the lights fade. Raise sensitivity above the default 70% to bring out quieter hits.
- **Performance** starts at High and 30 fps. Try Native display for a sharp 4K picture, Smooth for up to 60 fps or Reduce motion for steadier visuals.
- **General** lets you choose the startup view, silence or skip the opening title and run setup again.

### Switch views

| Shortcut | Action |
| --- | --- |
| **⌘1** | Return to the listening window |
| **⌘2** | Keep the 3D scene centered on your desktop with the album and lyrics at the bottom. Clicks pass through to the app underneath. Use the waveform in the menu bar to return. |
| **⌘3** | Toggle Visualizer Only. Your lyric style is saved for when you switch back. |
| **⌘F** | Enter or leave full screen |
| **⌘4** | Open your music library |

## How the beat and lyrics work

**Local files** drive the visuals directly from the audio being played. With **Apple Music or Spotify**, the lights follow lyric cues by default. For a live response to drums, bass and higher frequencies, turn on **Playback → System Beats**. This also lets the visuals follow instrumentals.

**System Beats is optional.** It analyzes all Mac audio, including other apps. Sorivalo uses no microphone and keeps audio in memory without saving or uploading it. Switching to local music or Preview stops system audio analysis, as does quitting. After a successful connection, Sorivalo remembers your choice for the next time you use Music or Spotify.

Open **Timing** in the player to see where the lyrics came from and how precisely they're timed. Sorivalo matches existing lyrics to the playback position. It doesn't transcribe audio.

- **Word timing** follows supplied word or syllable timestamps. Each word stays visible until the next one arrives.
- **Line timing** shows the whole line. To see individual words, turn on **Settings → Lyrics → Estimate missing word times**. Adaptive uses the song's pace, syllables and punctuation. Estimates can drift on held notes. Supplied word times always take priority.
- **Missing timing.** If a song lacks timestamps, the player closes or the lookup fails, the visualizer takes over quietly. Check **Timing** for a short explanation. Your lyric style returns when timing is available again. Turn off **Settings → Lyrics → Show the visualizer when timing is missing** to keep the album layout. Press **⌘T** to read plain text if available.

### Use your own music and lyrics

Add folders with **⌘D**. Sorivalo searches subfolders for unprotected MP3, M4A, AAC, WAV, AIFF, FLAC and CAF files that your Mac can decode. Search by filename or folder, then click a song to play from that point in the results. Use **Refresh** after adding files. Removing a folder from the library leaves the music on disk.

For a single session, drag files onto the window or press **⌘L**. This replaces the play queue. Pause any other music apps yourself to avoid playing two songs at once.

For a track called `Song.wav`, put any of these files in the same folder.

- `Song.ttml` can mark the start and end of each word, including held notes.
- `Song.lrc` marks when each line starts. Enhanced LRC also marks words.
- `cover.jpg`, `cover.png` or `folder.jpg` supplies artwork if the song has none. Without a cover, the default palette is silver on black.

Sorivalo checks TTML, then LRC, then embedded lyrics. To try another timed file on the current song, press **⌘O** and choose a UTF-8 LRC or TTML file under 2 MB.

## Troubleshooting

| What happens | What to try |
| --- | --- |
| The app doesn't follow the player | Start a song in the selected desktop app. In **System Settings → Privacy & Security → Automation**, enable Music or Spotify under Sorivalo. Return to Sorivalo and retry in **Settings → General** if needed. |
| Only the visualizer appears | Check **Settings → Visuals → Visualizer only** and **Timing** in the player. Press **⌘R** to retry a lookup. Some releases have no matching lyrics. |
| Lyrics appear early or late | Adjust **Timing** for this track. **⌘]** moves lyrics 0.1 seconds earlier, **⌘[** moves them later and **⌘0** resets. For Bluetooth delay across songs, use **Settings → Audio → Output delay**. |
| System Beats has no signal | Check **System Settings → Privacy & Security → Screen & System Audio Recording**, then retry in **Settings → Audio**. Some audio devices and protected streams may supply no usable signal. |
| Playback stutters | In **Settings → Performance**, choose **Use Economy at 30 fps and stop capture**. Try raising resolution again before re-enabling System Beats. |
| macOS asks for access after an update | macOS manages each permission. Rebuilding with a [local signature](https://developer.apple.com/forums/thread/751658) can cause another prompt. |

## Privacy and online services

- **Song lookup** uses [LRCLIB](https://lrclib.net) for Music and Spotify. Searches send title and artist, and may include album and duration. Spotify covers load from Spotify's image servers.
- **Local lookup is off by default.** Enabling it in **Settings → Lyrics** lets songs with an artist tag and no timed lyrics use the same lookup. An untagged title falls back to the filename without its extension. Folder paths stay on your Mac.
- **A second lookup** is optional. Enabling it also sends the title and primary artist to [AMLL](https://amll.dev) for community word timing.
- **On this Mac**, Sorivalo saves settings and chosen folders, using read-only bookmarks where supported. The queue and search index last only for the session. Sorivalo doesn't build a collection of downloaded covers or lyrics.

## Build from source

With Xcode selected, run these commands in Terminal from the project folder.

```sh
./test.sh
./build.sh
open Sorivalo.app
```

The scripts use Swift, Clang and Apple frameworks. No package installation or API keys are needed. The build creates a universal app for Apple silicon and Intel, verifies the packaged app and produces app and source ZIPs. Run `./make-dmg.sh` after building to create and verify `Sorivalo-macOS.dmg`.

<details>
<summary>Development builds and integration tests</summary>

Use `./build.sh --stage` to compile into `.build/release` without replacing the working app. Run `./package.sh` to package that staged build. Set `SORIVALO_SIGN_IDENTITY` to a valid Apple Development identity in your keychain for consistent signing across builds. The default is ad hoc signing. These scripts do not notarize the app.

Run the extended tests in a logged-in Mac session.

```sh
./test.sh --metal --sample --scripts --bookmarks
```

- `--metal` renders the scenes offscreen and checks animation, Reduce Motion and resource lifetimes across repeated cover changes. Add `--scene-frames --title-frames` to export frames and the startup sound in `.build`.
- `--sample` checks local playback in memory without speaker output. Use `--local /path/to/song.mp3` for a non-silent track over two seconds long.
- `--scripts` compiles the Music scripts and, when installed, the Spotify scripts.
- `--bookmarks` tests read-only access with temporary folders.
- Separately, `./test.sh --spotify-live` reads the current desktop Spotify track and requests artwork and lyrics over the network. Start a song first.

Run `Sorivalo.app/Contents/MacOS/Sorivalo --render` to regenerate the preview and style gallery.

</details>

<details>
<summary>Where to find the code</summary>

- [App](Sources/App.swift), [Commands](Sources/Commands.swift) and [Settings](Sources/Settings.swift) manage windows, menus and preferences.
- [Session](Sources/Session.swift) coordinates playback, artwork and lyric requests. [Music](Sources/Music.swift) talks to the two desktop players through AppleScript. [Library](Sources/Library.swift) and [LocalPlayer](Sources/LocalPlayer.swift) handle folders and playback.
- [Lyrics](Sources/Lyrics.swift) matches recordings. [Timing](Sources/Timing.swift) tracks the playhead and [LyricsEstimation](Sources/LyricsEstimation.swift) fills missing word times.
- [Capture](Audio/Capture.c) hands samples to a bounded buffer without waiting for rendering. [Rhythm](Sources/Rhythm.swift) tracks bass, midrange and treble attacks. [Spectrum](Sources/Spectrum.swift) supplies 32 frequency bands when a scene needs them.
- [Stage](Sources/Stage.swift) lays out the visuals. [Typography](Sources/Typography.swift), [Lighting](Sources/Lighting.swift) and [Orb](Sources/Orb.swift) draw the scenes. The 3D renderer has a [Metal shader](Sources/OrbShader.swift) and a [software fallback](Sources/OrbFallback.swift).

</details>

<details>
<summary>Performance and memory limits</summary>

The Core Audio callback copies mono samples without allocating memory. A [worker](Sources/Pulse.swift) checks the buffer every 16 ms and drops stale data if it falls behind. Repeated overload stops system capture. The capture tests measure sample transfer only. Check live playback separately with the intended speakers or headphones.

[Downloads](Sources/BoundedDownload.swift) use an ephemeral session. Each Spotify image is capped at 32 MB and each lyric response at just under 8 MB. Covers decode one at a time. Switching views releases the inactive canvas’s frame and cover references.

[Resolution](Sources/Resolution.swift) is independent of frame rate. These are upper limits in pixels. The visualizer uses fewer pixels in a smaller window.

| Setting | Centered 3D side | Animated border span | Cover decode limit |
| --- | --- | --- | --- |
| Economy | 576 | 960 | 1536 |
| Balanced | 960 | 1920 | 2048 |
| High | 1440 | 2880 | 3072 |
| Native display | View pixels | Window pixels | 4096 |

</details>

Before public distribution, review [Apple's signing and notarization guidance](https://developer.apple.com/macos/distribution/), provider terms and content rights. The [Spotify Developer Policy](https://developer.spotify.com/policy) restricts combining Spotify Platform content with third-party lyrics and synchronized visuals. How the [Developer Terms](https://developer.spotify.com/terms) apply to the desktop AppleScript interface remains unconfirmed.

For the guide and credits inside the app, open **Sorivalo → Support and Credits**.
