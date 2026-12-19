---
name: Rimlight
description: A macOS listening stage with timed lyrics and lighting sampled from the album cover.
colors:
  hot-fallback: "#ff9856"
  cool-fallback: "#9173ff"
  stage: "#0e0918"
  veil: "#0b0512"
  foreground: "#ffffff"
  secondary-text: "rgba(255,255,255,0.76)"
  track: "rgba(255,255,255,0.20)"
typography:
  display:
    fontFamily: "Avenir Next"
    fontSize: "128pt"
    fontWeight: 900
  headline:
    fontFamily: "Avenir Next"
    fontSize: "52pt"
    fontWeight: 700
  title:
    fontFamily: "Avenir Next"
    fontSize: "29pt"
    fontWeight: 700
  phrase:
    fontFamily: "Avenir Next"
    fontSize: "26pt"
    fontWeight: 500
  body:
    fontFamily: "Avenir Next"
    fontSize: "19pt"
    fontWeight: 500
  label:
    fontFamily: "Avenir Next"
    fontSize: "14pt"
    fontWeight: 600
rounded:
  sleeve: "4.5%"
spacing:
  control-gap: "14pt"
  control-inset: "28pt"
components:
  word:
    typography: "{typography.display}"
    textColor: "{colors.foreground}"
  phrase:
    typography: "{typography.phrase}"
    textColor: "{colors.secondary-text}"
  line:
    typography: "{typography.headline}"
    textColor: "{colors.foreground}"
  track-title:
    typography: "{typography.title}"
    textColor: "{colors.foreground}"
  artist:
    typography: "{typography.body}"
    textColor: "{colors.secondary-text}"
  progress:
    backgroundColor: "{colors.track}"
    height: "3pt"
  sleeve:
    size: "326pt"
    rounded: "{rounded.sleeve}"
---

# Design System: Rimlight

## Overview

**Creative North Star: "Concert projection"**

Each record supplies its own light. A sharp sleeve sits against an enlarged, darkened crop of the same artwork. Choose blurred artwork or black for quieter backgrounds. One bright word rises into place above the phrase that gives it meaning.

In the desktop overlay, the wallpaper and open windows take the place of the backdrop. A small sleeve, track details and the active lyric scene stay near the bottom of the screen.

**Key Characteristics:**
- Album colors along the perimeter
- Solid white lyrics with a quieter supporting line
- Native controls that recede in full screen

## Colors

### Primary

The most prominent hue in the sleeve lights the progress bar and part of the rim. Use silver for neutral artwork.

### Secondary

Use up to three distinct hues sampled from the cover for the bar and line gradients. Use a lighter tint of the dominant color when only one hue is present. Fixed presets override the cover colors.

### Neutral

Layer the full cover at 68% opacity or use the blurred sleeve at 39% over deep plum. Darken the bottom of the artwork to protect the controls. Use white for the title and cue, translucent white for supporting text and a fainter track for elapsed progress.

**The Sleeve Rule.** Change the light with the album and keep the lyric white.

## Typography

Use Avenir Next Heavy for the active word, Bold for a full line or song title, Medium for message bubbles, the supporting phrase and artist, and Demi Bold for status and time. Sizes above are AppKit points at the reference window size. Fit long lyrics down to 15 points. Wrap long messages into two rows and preserve the newest words. Truncate long metadata at the tail.

## Layout

Scale the stage by the smaller of width / 1100 and height / 650. The window minimum is 880 × 540 points. Start the sleeve at 9.3% of the width. Leave a 4.8% gap to the lyric column, which ends at 93.4%. Center the cue and phrase within that column. Reserve 48 points below the composition while controls are visible.

Clamp desktop scale to 0.8–1.5. Position the 61-point sleeve 40 points from the left and 35 above the safe bottom, all scaled. Center the lyric in the middle 46% of screen width.

## Elevation & Depth

A soft black shadow separates the sleeve from its blurred image. A smaller black shadow helps overlay text stand out against the desktop. The transparent panel has no window shadow.

## Shapes

Clip the sleeve to a gently rounded square at either size. Keep the progress bar straight and flush with both sleeve edges. Let the rim fade inward.

## Components

- **Words** pairs a large cue with its phrase. The cue rises 22 scaled points and grows from 87% to full size. On the desktop it rises 12 points without scaling.
- **Lines** replaces both text rows with one centered line. Desktop words and lines use Heavy at 62 and 32 scaled points respectively.
- **Edge glow** varies the rim opacity with each pulse. Reduce Motion holds the pulse at 0.24 and removes the word entrance.
- **Messages** scrolls the completed bubble upward as the next enters, preserving continuity through short rests. Reduce Motion presents the final positions immediately.
- **Controls** group transport, styles, timing and view shortcuts in a dark translucent bar. In full screen the bar can hide after three seconds of inactivity.
- **Settings** groups persistent options by General, Visuals, Lyrics, Audio and Performance. Keep visual customization close to the player.

## Do's and Don'ts

### Do
- **Do** align track details and timestamps with the sleeve.
- **Do** keep the desktop overlay transparent and click-through.

### Don't
- **Don't** give the silent preview’s sunset colors to every album.
- **Don't** pulse the lyric size on each beat.
