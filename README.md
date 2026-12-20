# Rimlight for macOS

By Rishit Chugh

A free local music player and companion for Apple Music and Spotify for Intel and Apple silicon Macs running macOS 14.2 or newer. It runs in a window, full screen, or as a click-through desktop overlay. See [Quick Start](Quick%20Start.txt) for permissions and controls.

![Seventeen lyric scenes and examples of edge lighting in the silent preview](Styles.png)

## First launch

A 1.55-second title plays once at launch, including before first setup. The opening waveform follows the same two envelopes as a short synthesized sound bundled with the app. Click to skip. Settings → General → On launch allows a silent title or no intro. Reduce Motion holds a still frame. Opening songs directly skips the intro.

The welcome screen starts with Ferrofluid, Words and Coastline. Reopening setup keeps your saved choices. Skip either customization step. Choosing Apple Music or Spotify checks Automation access for that player even when nothing is playing. A denial offers a retry or another source. System beats is a separate opt-in for analyzing all Mac audio. Without it the visualizer follows lyric timing. Local playback and Preview need neither permission. Settings → General can reopen setup.

## Apple Music and Spotify

Start a song in the Music or Spotify desktop app and select the matching source in the player, Playback menu or Settings → General. Allow Rimlight to control that app when macOS asks. Each player has its own Automation permission. Rimlight remembers denials independently for Music, Spotify and system audio. If you decline, enable the player under System Settings → Privacy & Security → Automation → Rimlight. Rimlight silently rechecks a previously denied player when it opens or when you return to Rimlight. General also offers an explicit retry. macOS remains the authority for each grant.

Rimlight follows one Mac app at a time using AppleScript. Play, pause, previous and next go to the selected app. Sign in directly in Spotify. This integration needs no Spotify Web API account and does not follow a browser tab. Spotify provides an artwork URL. Rimlight downloads the cover from Spotify’s image servers. Both players use separate lyric sources as described below.

## Local music library

Use File → Add Music Folder (Command-D). Rimlight saves only the folder paths on this Mac and scans recursively in the background when the library opens. Search filenames and folders with Command-4, then choose a song to queue the visible list from that position. Refresh to find changes. Removing a folder leaves the files and active queue intact. Scanning skips hidden files, packages and symbolic links.


For one-time playback, press Command-L, drag audio files onto the window, or choose Rimlight from Finder’s Open With menu. Opening several files makes a play queue. The previous and next controls wrap on a manual press. Playback stops at the end of the last track. The queue lives only in memory. Switching away stops the local player. Returning to local files prepares the selected song paused. Music and other external players keep their own playback state.

Try [First Light](Samples/First%20Light.mp3) with its [timed visual poem](Samples/First%20Light.lrc) in the same folder. The 12-second instrumental, artwork and words were made for this demo. The text is synchronized to the arrangement.

- The file picker accepts MP3, M4A, AAC, WAV, AIFF, FLAC and CAF. Codec support depends on the Mac and the file must be unprotected.
- Local audio goes from AVAudioPlayerNode through a mixer. A copy of the decoded samples feeds the visualizer. This mode requires neither Music automation nor system audio recording permission.
- For a file named Song.mp3, Rimlight checks Song.ttml and Song.lrc before embedded lyrics. It reads album art from the tags, then checks cover.jpg, cover.png and folder.jpg next to the audio file. If no timing is found, a temporary centered visualizer replaces the lyric area by default. An explicit 3D Off choice is respected. Turn off automatic switching in Settings → Lyrics. Plain text remains available in the transcript.
- Online lookup for local music is optional and defaults to off. When enabled under Settings → Lyrics, missing synchronized lyrics can be requested using title, artist, album and duration. If the title tag is blank, the file’s base name serves as the title. Audio and folder paths stay local.

## Controls

Use the gear or Command-comma to open Settings. General sets the source and startup view. Visuals controls backgrounds, colors and layout. Lyrics controls timing and online providers. Audio sets system capture, pulse decay and a global delay for headphones or speakers. Performance controls frame rate and motion. The player keeps its lyric, lighting, 3D and per-song timing controls.

**Words** keeps a fixed center. **Drift** moves between nearby positions in larger windows, with shorter hops for quick passages. Both keep a fixed position in the desktop overlay and with Reduce Motion. In the player’s Lyrics menu or Settings → Lyrics, choose Lift, Drag, Split, Pop or Shuffle for word changes. Shuffle avoids consecutive repeats and replays the same sequence after a seek. It runs independently of style shuffle on song changes.

Turn off **Show full line** to hide the supporting phrase in Words, Drift, Echo, Stamp, Arc, Split flap, Glass chimes and Vinyl. Songs with only line timing still show the main lyric. Turn on estimates to see individual words for those songs.

Messages scrolls completed bubbles upward over 320 ms or less, keeping up to four rows in the window and three on the desktop. Every lyric style holds the latest word or line until the next one starts, including instrumental breaks. The final lyric stays through the outro. Seeking before the first cue or switching songs clears it. The current playhead determines the visible history, so seeking can rebuild the conversation immediately. Visual holds never extend the actual beat cue.

**Visualizer only** (Command-3) works in the window and full screen. The 3D menu also has a dedicated Full screen visualizer button. The player hides lyrics, status and track details without erasing the saved lyric choice. If 3D was off it uses Ferrofluid temporarily. Move the mouse to reveal controls. Command-F toggles full screen separately. The window background defaults to the current album artwork, cropped to fill. The desktop overlay always remains transparent.

## Scenes

Toggle any combination of 3D, lyric and lighting shuffle in Settings → Visuals. New songs pick different styles without overwriting manual choices. Pausing, seeking and reloading lyrics keep the same styles. Off and Visualizer Only choices are respected.

- Paper Chorus animates folded paper by word. With line timestamps the entire ribbon unfolds together.
- Coastline layers attack snapshots over eight seconds of playback. A seek or track change clears the old ridges.
- Sound Lathe turns a four-second history of sound into glass grooves. Tesla Coil keeps the winding still and sends branching discharges to the window edges. Each strike responds to a separate frequency band.
- Lava blends a central pool with 20 circulating and escaping drops. Both scenes extend past the artwork slot in the window and in full screen. The desktop overlay stays compact.

- Constellation connects individual word-stars. With line-only data, the whole formation appears together. Seeking reconstructs the same pattern.
- Glass chimes hangs words on translucent prisms that swing at each word onset. Vinyl etches the phrase around a rotating record. Split flap animates hinged letter tiles.
- Cut glass uses frequency-driven panes around the display. Trefoil maps the 32 frequency bands to sections of a rotating knot. Its thickness and highlights change along the length of the loop.

## Timing

The public [MusicKit hasLyrics property](https://developer.apple.com/documentation/musickit/song/haslyrics) indicates availability. Rimlight reads playback position and metadata through each player’s scripting dictionary. It sends the song title, artist, album and duration to LRCLIB to find timestamps. The optional AMLL search also sends the title and primary artist to api.amll.dev.

- **Word timing** uses the supplied word or syllable cues. [LRCLIB](https://lrclib.net/docs.txt) can return a [Lyricsfile](https://github.com/tranxuanthang/lyricsfile/blob/main/SPECIFICATION.md) with measured words. Rimlight parses a subset of block-style YAML and falls back to LRC. Enable [AMLL](https://amll.dev/reference/http-api/native) in Settings → Lyrics for an additional community TTML lookup. Import a local Enhanced LRC or TTML file for the current song with Command-O.
- **Line timing** displays a whole phrase at its line timestamp. This is the default for songs with no word data. Word-oriented styles can fall back to a line. Untimed text opens in a manual transcript.
- **Estimated words** is opt-in for live playback. Adaptive uses the median singing pace inferred from other lines, a syllable heuristic and punctuation. Even spacing and Word length offer simpler alternatives within the same vocal span. None can reliably tell which vowel was sustained. The Timing slider shifts the whole song and cannot correct individual words.
- **Mixed timing** preserves measured cues and applies the selected fallback to the remaining lines. Messages alternates sides by lyric row, without attempting singer identification.

Community coverage and timing vary with recording, language, spelling and song version. There is no live transcription or forced alignment. No private Apple lyrics endpoint is used.

## Colors and movement

**Visual colors** in Lights, 3D and Settings → Visuals defaults to Album cover. The artwork worker samples a 48 × 48 thumbnail, ranks hues by saturation and brightness and builds a three-stop gradient for bars, rails and ribbons. A single hue gets a lighter tint. Monochrome covers get silver. Local songs without a cover use silver on black. Custom offers three persistent sRGB stops via the system color panel or #RRGGBB. Edge glow and 3D use the first and last. Choose Neon, Sunset, Ocean or Silver for a consistent appearance across songs.

**Sensitivity** in Lights, 3D and Settings → Audio is one shared preference, starting at 70%. The reset arrow restores this value. Sensitivity controls the threshold for detecting quieter attacks, the movement of reactive lights and the amplitude of 3D effects. Brightness and pulse decay remain independent. Steady stays constant, and Reduce Motion takes precedence.

## Audio and performance

Local pause keeps the audio graph ready for 1.5 seconds, then releases the analyzer and suspends the engine. Play and pause update the local clock immediately. If the player reports playback at a stationary position during loading, Rimlight holds the lyric and beat clock until the playhead advances. Artwork decoding stays off the serial Music executor.

System beats starts off. After a successful opt-in, it reconnects for Apple Music and Spotify on launch and when switching back from Local or Preview. Quitting stops analysis. Switching it off, an audio connection failure or overload clears the saved choice. macOS manages authorization separately. The development build uses ad hoc signing, so a rebuilt binary can prompt again. [Apple explains why code identity matters](https://developer.apple.com/forums/thread/751658). [Core Audio](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps) provides the Mac output mix to a private input-only aggregate. Other apps can trigger effects. Some routes or protected streams may give no usable signal. The indicator distinguishes system beats, lyric pulse, missing signal and preview.

The HAL callback in Audio/Capture.c copies mono Float32 into a bounded single-producer/single-consumer buffer. It allocates nothing, never waits for the renderer and drops incoming visualization samples when full. A separate worker reads every 16 ms, discards stale backlog, measures bass, midrange and treble levels every 10 ms and optionally computes a Hann-windowed 2,048-point FFT for 32 bands. The three bands have independent thresholds and retrigger intervals. A continuous level envelope keeps softer passages moving between attacks. Pulse-only effects avoid the FFT. Frequent queue drops disable analysis. Audio samples stay in memory. If a device still glitches when capture starts, disable the waveform switch. Cue-driven visuals remain available.

Settings → Performance separates frame rate from render resolution. The defaults are 30 fps and High. Choose Smooth for up to 60 fps. Native display uses the window’s backing scale, including when moving to a different screen. Animated borders draw only the visible strips. Higher quality uses more memory and GPU time. Cover detail depends on the image the player supplies.

| Resolution | 3D side | Animated border span | Artwork decode limit |
| --- | --- | --- | --- |
| Economy | 576 px | 960 px | 1536 px |
| Balanced | 960 px | 1920 px | 2048 px |
| High | 1440 px | 2880 px | 3072 px |
| Native display | View pixels | Window pixels | 4096 px |

These limits never increase the 3D canvas beyond its display size. For example, a 3840 × 2160 full-screen visualizer uses a 2160 × 2160 square for the centered object at Native display. Static layers and unchanged text are reused. Reduce Motion removes most visual movement. Capture and the GPU are independent of lyric lookup.

## Development

With Xcode selected, from the project directory run

```sh
./test.sh
./build.sh
open Rimlight.app
```

For a consistent development signature across builds, set `RIMLIGHT_SIGN_IDENTITY` to the same valid Apple Development identity in your keychain before running `./build.sh`. With no identity specified, development builds use ad hoc signing. This script does not notarize the app.

Run `./test.sh --bookmarks` in a normal Mac session to verify read-only folder access using temporary test directories. Saved library paths upgrade on the next scan. Removing a folder removes its bookmark. Existing paths remain usable on volumes without bookmark support.

Run `./test.sh --sample` from a normal Mac terminal for the local playback integration test. This uses manual rendering to memory with Apple’s installed audio components. It produces no speaker output. Use `./test.sh --local /path/to/song.mp3` for an additional non-silent track over two seconds long.

Use `./test.sh --metal` to render every 3D effect at two audio levels in an offscreen GPU texture. It also checks full-frame arc reach, motion over time and Reduce Motion. Add `--scene-frames --title-frames` to export short image sequences and the cue in .build.

The scripts use the macOS SDK, Swift, Clang and Apple frameworks. No external packages or API keys are needed. A running instance picks up the new build on relaunch. Use `./build.sh --stage` to compile in .build/release without updating the working app. `./package.sh` copies the staged app and validates the extracted ZIP and creates the source ZIP. Run `./make-dmg.sh` afterwards to create the disk image. `Rimlight.app/Contents/MacOS/Rimlight --render` writes the silent sample gallery. Run `./test.sh --scripts` in a logged-in desktop session to compile the Apple Music scripts and, if installed, the Spotify scripts. Run `./test.sh --spotify-live` only with a song open in Spotify. It checks live playback, loads cover art and performs the usual LRCLIB lookup without changing playback or recording audio.

- App, Commands, Settings and Controls own windows, the menu bar and the SwiftUI popover. Preferences maintains shared state and persists customization.
- Session owns playback polling, cancellation and source changes. LocalPlayer manages the audio graph. LocalFiles handles metadata, file selection and queue state. Library and LibraryView manage saved music folders, indexing and search. Music serializes scripting requests off the main thread. Timing and Lyrics files implement matching, parsing, clock correction and cue selection.
- Stage, Presentation and Render files share layout and layer composition. Palette samples colors on artwork changes. Typography, Lighting and Orb files draw individual scenes. OrbShader contains the Metal source. OrbFallback provides a software path.
- Pulse, Rhythm, Spectrum and Audio/Capture handle system audio separately from the display link.

Tests use generated cues and tones. Capture tests exercise buffer wraparound, a stalled reader and concurrent handoff. Their timings describe memory copies on the test machine, not end-to-end latency. Before release test live playback through the intended speakers, headphones and Bluetooth devices, denied permissions, external displays, full screen and seeking.

## Storage and resource lifetime

Rimlight persists preferences and selected music folders. The queue and search index live in memory. Network requests use an ephemeral session with response caching, cookie storage and saved credentials disabled. Streaming caps are 32 MB per Spotify cover and under 8 MB per lyric response. Covers decode one at a time. The active song and visible layers keep the data needed to draw them. Switching views discards the inactive canvas’s frame, display buffers and old cover reference. Turning off 3D releases the Metal view’s drawable resources.

Run `./test.sh --metal` for the offscreen canvas lifetime checks, including 64 cover replacements. These tests cover object retention in the tested paths. They do not measure long-session memory under every display or audio configuration. Packaging scripts remove their own temporary directories on exit. The compiler cache, diagnostics and staged app in `.build` belong to the development workspace and stay outside the distributed app.

## Support and credits

Open **Rimlight → Support and Credits** or **Settings → Support**. The guide ships in the app. There are no automatic requests for ratings or financial support. After publication, set `RimlightRepositoryURL` and `RimlightSupportURL` in Info.plist before building. The first accepts a public GitHub repository URL, the second a public GitHub Sponsors or Buy Me a Coffee profile. Empty values keep the corresponding buttons hidden. Never embed account numbers or credentials.

## Sharing

The ZIP contains an ad-hoc signed app and quick-start instructions. No purchase, activation server or subscription is required. A downloaded build may be blocked by Gatekeeper. See [Apple's distribution guide](https://developer.apple.com/macos/distribution/) for Developer ID signing and notarization. A DMG is another container for the same app. It does not change signing requirements. Review provider terms and content rights before public distribution. The [Spotify Developer Policy](https://developer.spotify.com/policy) restricts combining Spotify Platform content with third-party lyrics and synchronized visuals. How the [Developer Terms](https://developer.spotify.com/terms) apply to the desktop app’s AppleScript interface remains unconfirmed.
