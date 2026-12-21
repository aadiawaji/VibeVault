# BetterMusic

A personal iPhone music player for TikTok audio you can't find on streaming services: sped-up songs, slowed and reverb remixes, gym edits, original sounds and mashups.

**Find a TikTok you love → save it → BetterMusic keeps the exact audio → it plays offline, with the screen locked, through your AirPods.**

Native Swift and SwiftUI, iOS 17+, no third-party dependencies, no backend, no account. Everything stays on your iPhone.

---

## Features

| | |
|---|---|
| **Saved-video import (main path)** | In TikTok tap *Share → Save video*, then in BetterMusic tap **Add → Choose Videos**. You can pick up to 20 at once. The audio is extracted **on the iPhone** by copying the original AAC stream as-is (passthrough), so it's bit-for-bit the audio from the video. Progress shows for each item, including iCloud downloads, and a failure never stops the rest of the batch. |
| **Files and "Open in"** | Import MP3, M4A, WAV, AIFF, FLAC, CAF or any video from the Files app, or share a file to BetterMusic. Audio files are kept byte for byte. |
| **TikTok links (optional extra)** | Paste a link, or share a TikTok to **BetterMusic** from TikTok's share sheet. BetterMusic makes one attempt to fetch the audio. If that fails, it says why in one line and offers **Import Saved Video Instead**, reusing the link's title, creator and cover. |
| **Background playback** | Keeps playing when the phone is locked or you switch apps. Lock Screen, Control Center and Dynamic Island controls, AirPods and Bluetooth play/pause/next/previous, and scrubbing from the Lock Screen. Pauses when you take your AirPods out, and resumes after phone calls. |
| **Offline library** | Audio is stored in the app's private storage (`Application Support`). The library survives relaunches and updates, and importing never touches existing sounds. If the database is ever damaged, BetterMusic rebuilds the library from the audio files. |
| **Music player** | Full-screen player with an artwork-tinted background, swipe the cover to skip, and double-tap it to like. Scrubber, shuffle, repeat (all or one), queue (play next, add to queue, reorder), sleep timer, and AirPlay. A mini-player is always one tap away. |
| **Organise** | Playlists with automatic collage covers or your own cover, likes, recently played, most played, sorting, instant search, rename, edit the creator, custom artwork, and **non-destructive trim**. "Cut last 3s" removes TikTok's logo outro. |

---

## Install on your iPhone (Mac required)

Upgrading an existing installation? Keep the same signing team and bundle identifier, and install over the existing app. BetterMusic moves your library to its new folder on first launch. Deleting the existing app removes its local files.

### 1. One-time Mac setup

```bash
# Xcode from the Mac App Store (Xcode 16 or newer), then:
xcode-select --install          # command line tools, if not already installed
brew install xcodegen           # https://brew.sh if you don't have Homebrew
```

### 2. Get the code and generate the Xcode project

```bash
git clone https://github.com/aadiawaji/bettermusic.git
cd bettermusic
xcodegen                        # creates BetterMusic.xcodeproj from project.yml
open BetterMusic.xcodeproj
```

The `.xcodeproj` is generated, so it isn't committed to Git. Run `xcodegen` again after pulling changes that add or remove files.

### 3. Signing (free Apple ID works)

1. Xcode → **Settings → Accounts** → add your Apple ID.
2. Select the **BetterMusic** project → for **each** target (`BetterMusic` and `BetterMusicShare`) → **Signing & Capabilities** → tick *Automatically manage signing* → pick your **Personal Team**.
3. If Xcode says the bundle identifier isn't available, open `project.yml`, change `BETTERMUSIC_BUNDLE_ID` to something unique (for example `com.yourname.bettermusic`), and run `xcodegen` again.
   - Tip: put your team ID in `DEVELOPMENT_TEAM` in `project.yml` so you don't have to pick it again after each `xcodegen`.

### 4. Run on the phone

1. Connect the iPhone with a cable (the first time) and unlock it. Choose it as the run destination at the top of Xcode.
2. On the iPhone: **Settings → Privacy & Security → Developer Mode → On** (it restarts).
3. Press **⌘R**. The first time, iOS blocks the app: go to **Settings → General → VPN & Device Management → your Apple ID → Trust**.
4. Run the unit tests with **⌘U** (optional).

> **Free Apple ID:** apps signed with a free account expire after **7 days**. When the app stops opening, **don't delete it**. Reconnect the phone and press ⌘R again. Installing over the expired app keeps all your sounds and playlists. With the paid Developer Program ($99/yr), installs last a year.

---

## Using it

**The gym flow**
1. In TikTok: **Share → Save video** on the edit you love.
2. In BetterMusic: **Add → Choose Videos** → pick it. It's saved within a few seconds.
3. Give it a name, which you can do right in the import card.
4. Play it, lock the phone, and put it in your pocket. AirPods controls work.

**Sharing from TikTok:** **Share → More (…) → BetterMusic** the first time; after that BetterMusic appears in the row. BetterMusic opens and tries the link. If TikTok doesn't allow it, tap **Import Saved Video Instead**.

**Pin a playlist** by opening it and tapping the pin beside the **…** menu. You can also swipe right on a playlist in **Library → Playlists**. Pins appear below the playback controls on Home and come first in the playlist picker, newest pin first. Long-press a pinned playlist on Home to unpin it.

**The TikTok outro:** saved TikToks can end with a few seconds of logo jingle. Open the sound's **… → Edit Details & Trim → Cut last 3s**. The original file is never changed, so you can always reset it.

**No "Save video" button?** The creator turned off downloads. Screen-record the TikTok with sound on (Control Center → Screen Recording), then import the recording from Photos.

---

## How it's built

```
project.yml                    XcodeGen project (app + share extension + tests)
BetterMusic/
  App/                         App entry, Info.plist (background audio, URL scheme, document types), router
  Models/                      SwiftData models: Track (with non-destructive trim), Playlist (ordered IDs)
  Services/
    PlayerController           AVPlayer engine: queue, shuffle, repeat, trim, sleep timer, state restore
    AudioSessionManager        .playback session, interruptions, route changes (AirPods removed → pause)
    NowPlayingService          Lock Screen info + remote commands (AirPods / Bluetooth / Control Center)
    MediaExtractor             On-device extraction: audio-only passthrough → .m4a, verified before saving
    ImportCenter               Imports one at a time, progress per item, retry
    TikTokResolver             Optional, isolated, best-effort link import
    FileStore / LibraryStore   On-disk files and library operations; database recovery
  DesignSystem/                Theme (warm charcoal and tangerine), generated artwork, artwork tinting
  Views/                       Home, Library, Search, Player (full, mini, queue), Import, Playlists, Track editor, Settings
BetterMusicShare/                Share Extension → opens bettermusic://import?url=…
BetterMusicTests/                Unit tests (link and page parsing, trim, playlists, formatting)
```

Design decisions:
- **Background audio** comes from `UIBackgroundModes = audio` together with the `AVAudioSession` `.playback` category. Lock-screen and headphone controls go through `MPRemoteCommandCenter`.
- **Exact audio:** video imports build an audio-only composition and export it with `AVAssetExportPresetPassthrough`, so the original stream isn't re-encoded. If passthrough isn't possible, it falls back to Apple's high-quality AAC encoder. Audio files are copied untouched.
- **Only file names are stored**, because the app's container path changes between installs. Files live in `Application Support/BetterMusic/Audio`.
- **No App Group** is needed, so the app works with a free Apple ID. The Share Extension hands the link over through a URL scheme. If iOS doesn't allow that, it copies the link and the app's paste banner picks it up.

---

## Honest limitations

- **Tested in the iOS simulator.** Check audio routing, lock-screen controls and sharing on your iPhone.
- **TikTok link import is best effort.** TikTok has no public API for downloading audio. BetterMusic reads TikTok's public web page, which TikTok can change at any time and which some videos (private, region-locked, downloads off) won't allow. Automated downloading is also against TikTok's Terms of Service. This is a personal-use convenience, and the app is designed so that when it fails, nothing else breaks. **Saved-video import doesn't depend on TikTok's website and always works.**
- **Share Extension → app hand-off** uses the responder-chain method that works on current iOS (18–26). If a future iOS blocks it, the extension copies the link instead and tells you so.
- **Free Apple ID:** reinstall every 7 days (your library is kept).
- **Respect creators:** use this for your own listening only. Don't redistribute other people's audio.
