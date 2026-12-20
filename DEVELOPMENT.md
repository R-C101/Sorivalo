# Building Sorivalo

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

- `--metal` renders the scenes offscreen and checks animation, Reduce Motion and resource lifetimes across repeated cover changes. Add `--scene-frames --title-frames --guide-frames` to export frames and the startup sound in `.build`.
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

## How the demo was recorded

The video uses the local player with [HoliznaCC0’s recording of House of the Rising Sun](https://freemusicarchive.org/music/holiznacc0/house-of-the-rising-sun/house-of-the-rising-sun/) ([CC0](https://creativecommons.org/publicdomain/zero/1.0/)). The video starts 26.4 seconds into the recording. A matching enhanced LRC file supplies the word times. These timings were prepared for this performance. They are not generated live.

A local capture tool ran the app’s player, canvas and controls with a temporary preferences profile. It saved the audio from AVAudioEngine in manual rendering mode and captured the player window and its popovers every 1,600 audio frames at 48 kHz. Automated button presses selected Messages, Sound Lathe, Paper Chorus and Visualizer only. The GIF uses excerpts from that take. The separate opening preview uses the launch renderer and sound, then plays an instrumental passage through Tesla Coil and Lava.

To see the sung section in the player, open the MP3 in [Samples](Samples) alongside its matching LRC file. Choose Drift, DJ Bars, Neon and Ferrofluid. Turn off Show full line.


## Publishing a release

Group related changes into a single release. Update the version and build number in Info.plist and the version in Quick Start.txt. Run the extended tests, build the universal app, then run `./make-dmg.sh`. Mount the resulting image read-only and check the installation layout, Applications link and app signature.

Push the tested commits to main. Publish a GitHub release tagged with the version, such as `v1.0.1`, at that commit. Include short user-facing notes covering the whole batch and attach `Sorivalo-macOS.dmg`. Keep that filename stable for the README download link. Fetch the published DMG using that link and compare its SHA-256 digest with the local build.

### Finder layout

The installer uses [Background.swift](Installer/Background.swift) for a standard and Retina background. Finder positions the actual app, Applications link, sample folder and guide using the checked-in FinderLayout template. To change their positions, edit [layout.py](Installer/layout.py) and regenerate the template with `uv run --with ds-store==1.3.4 --with mac-alias==2.2.4 python Installer/layout.py`. Normal builds use the template directly.
