# Sorivalo user guide

[Back to Sorivalo](README.md)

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
- **General** lets you choose the startup view, silence the opening title, reopen the player guide or run setup again.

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
- Sorivalo saves settings and chosen folders on your Mac, using read-only bookmarks where supported. The queue and search index last only for the session. Sorivalo doesn't build a collection of downloaded covers or lyrics.
