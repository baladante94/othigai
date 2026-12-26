# Othigai

A teleprompter for macOS that sits just under your camera, so you look at people while you read. "Othigai" (ஒத்திகை) is Tamil for rehearsal.

![The Othigai prompter with a sample script](docs/screenshots/prompter.png)

![The script editor](docs/screenshots/editor.png)

"Hide from screen sharing" is on by default. It is off here only to take the picture.

## Features

- **Floating prompter:** see-through, resizable, stays on top of every Space and full-screen app
- **Hidden from screen sharing:** on by default
- **Scroll only while you speak:** on-device speech detection, so fans, hum and typing do not move the script
- **Live call captions:** your mic is labelled "You", the call audio is labelled "Them"
- **Snap under the camera:** one shortcut to dock below the notch
- **Script editor:** multiple scripts, rich text paste, resizable images
- **Note mode:** static, editable notes in place of the scrolling script
- **Click-through:** use the apps behind the prompter

Screen-share hiding is not guaranteed. Some capture tools can still see the window, so test your meeting app with a second device first.

## Requirements

- Apple silicon Mac
- macOS 14 or later

## Install

1. Download `Othigai.dmg` from [Releases](../../releases/latest).
2. Open it and drag Othigai into Applications.
3. The app is not notarized. If macOS blocks the first launch, go to System Settings, Privacy & Security and choose **Open Anyway**.

## Updates

From 1.7, Othigai checks for a new version once a day and offers to install it. Use **Check for Updates…** in the menu bar menu any time, or turn on **Install Updates Automatically**. Updates are signed, and nothing installs without your choice unless you turn that on. Anyone on 1.6 or older needs to download 1.7 once by hand.

## Shortcuts

They work while Zoom, Meet or Teams is in front.

| Shortcut | Action |
|---|---|
| ⌃⌥Space | Play or pause |
| ⌃⌥↑ / ⌃⌥↓ | Faster or slower |
| ⌃⌥← / ⌃⌥→ | Jump back or forward |
| ⌃⌥R | Start again from the top |
| ⌃⌥H | Show or hide the prompter |
| ⌃⌥D | Snap under the camera |
| ⌃⌥N | Note mode |
| ⌃⌥T | Click-through |
| ⌃⌥V | Add the clipboard to the script |
| ⌃⌥L | Live captions |

## Voice-activated scrolling

Click the mic button next to the play controls, or choose **Scroll Only While Speaking** in the menu bar, then press play. The icon is orange while waiting and green while it hears you.

It detects speech but does not follow your words. A TV, people nearby or a call on speakers count as speech too.

## Live captions

Press ⌃⌥L or the waveform button. The last lines show at the bottom of the prompter, and **Copy Call Transcript** in the menu bar copies the whole session.

Use headphones, otherwise your mic picks up the other side and labels it "You". Tell people on the call that you are transcribing, as some places require their consent.

## Permissions

| Permission | Needed for |
|---|---|
| Microphone | Voice-activated scrolling, captions |
| Speech Recognition | Captions |
| Screen & System Audio Recording | Captioning the other side (restart the app after allowing) |

The app is ad hoc signed, so macOS may ask again after an update.

## Privacy

Audio is processed on your Mac and never saved or sent anywhere. Captions stay in memory and are gone when you quit. If your language has no on-device model, captions stay off.

Scripts are saved in `~/Library/Application Support/Othigai/scripts.json`.

## Build

Needs the Xcode command line tools.

```bash
./build.sh
```

The DMG is written to `dist/Othigai.dmg`. `./release.sh` also writes the signed `dist/appcast.xml`; attach both to the GitHub release.

## License

[MIT](LICENSE)
