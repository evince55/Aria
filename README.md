# Aria: a free, open-source music player for your own music

[![iOS 16.6+](https://img.shields.io/badge/iOS-16.6%2B-black?logo=apple)](#install)
[![SwiftUI](https://img.shields.io/badge/SwiftUI-zero%20dependencies-orange?logo=swift)](#how-its-built)
[![tests](https://img.shields.io/badge/tests-475%20XCTest%20%2B%20121%20backend-brightgreen)](#develop)
[![license: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

## Contents

[Overview](#overview) · [Demo video](#demo-video) · [Screenshots](#screenshots) · [Features](#features) · [How it's built](#how-its-built) · [How it came together](#how-it-came-together) · [Bugs worth telling](#bugs-worth-telling) · [Reflections and next steps](#reflections-and-next-steps) · [Install](#install)

## Overview

I wanted an iPhone music player that plays my own files well, has a serious equalizer, and doesn't need a subscription. So I built one.

**Aria is an iPhone music player for music you already own.** You can import files straight from the Files app, shape the sound with a 10-band equalizer (including tuning profiles for hundreds of specific headphones), build playlists, and stream from your own home server. It works fully offline, with no account, and every feature is free.
<!-- EUGENE: change the first paragraph if the real reason was different. This is your story, in your words. -->

- **Built from scratch in SwiftUI** with zero third-party libraries.
- **Tested:** 475 automated iOS tests plus 121 tests for the server.
- **Self-hostable:** an optional Python server (Docker, one command) adds streaming, offline downloads, and plain-language library search.
- **Open source** under the MIT license.

## Demo video

<!-- EUGENE: upload to YouTube as UNLISTED (not private), then replace VIDEO_ID in both places below. Test the link in an incognito window. -->
[![Watch the Aria demo](https://img.youtube.com/vi/VIDEO_ID/maxresdefault.jpg)](https://www.youtube.com/watch?v=VIDEO_ID)

*A walkthrough with voiceover: importing music, the player, the equalizer and AutoEQ headphone profiles, and searching a home server.*

## Screenshots

<p align="center">
  <img src="docs/store/screenshots/6.9/01-library.png" width="190" alt="Library tab listing imported tracks with file size and format badges">
  <img src="docs/store/screenshots/6.9/02-player.png" width="190" alt="Full-screen player with album art, scrubber and playback controls">
  <img src="docs/store/screenshots/6.9/03-eq.png" width="190" alt="10-band equalizer with a Bass Boost preset applied">
  <img src="docs/store/screenshots/6.9/04-autoeq.png" width="190" alt="AutoEQ headphone profile search showing Sennheiser HD models">
</p>

*Left to right: the **Library**, with each file's size and format (MP3, FLAC); the **player**; the **10-band equalizer** with a preset applied; and **AutoEQ**, which tunes the sound for your specific headphones based on published measurements.*

## Features

- **Local library:** import FLAC, ALAC, MP3, AAC, AIFF and WAV files from the Files app.
- **Equalizer:** 10-band parametric EQ, with presets and AutoEQ headphone profiles.
- **Playlists:** smart playlists, M3U import and export, and bulk folder import.
- **Your own server:** connect to Navidrome, another Subsonic server, or the Aria server.
- **Offline downloads:** save tracks from the Aria server to your phone.
- **Ask Your Library:** search your library in plain language (needs the Aria server).
- **Free:** every feature is included, with no purchases or subscription.

## How it's built

| Part | Tools |
|---|---|
| **iOS app** | Swift, SwiftUI, AVFoundation, a real-time audio tap (`MTAudioProcessingTap`) for the EQ, XCTest |
| **Server** (optional) | Python, FastAPI, yt-dlp, SQLite, Docker Compose |
| **Networking** | HTTPS through a Cloudflare Tunnel, or a private Tailscale network |
| **Library search** | Hybrid keyword + semantic search (BM25 + sqlite-vec) |

## How it came together

| When (2026) | Milestone |
|---|---|
| **May 14** | First commit: an empty SwiftUI project. |
| **Jun 23 to 28** | Redesign (glass tab bar, blurred player, haptics), local file playback, and a rebuilt equalizer that processes audio in real time. |
| **Jun 30 to Jul 8** | Hardening: saved queues, database versioning, an API key, and a security audit of the server. |
| **Jul 20 to 30** | Parametric EQ with AutoEQ, smart playlists, M3U import/export, and plain-language library search. |
| **Aug 3** | Support for Subsonic servers like Navidrome, so people can use the server they already run. |
| **Sep 3** | Found and fixed a hidden import bug while shooting App Store screenshots (see below). |
| **Nov 4 to 8** | One-command Docker setup for self-hosting, and an auto-updater fix for the server. |

240+ commits and 85+ merged pull requests over about six months.

## Bugs worth telling

<details open>
<summary><b>The Import button that did nothing for six weeks</b></summary>

<br/>

When I added folder and playlist import, the Library screen ended up with three file pickers attached to the same view. SwiftUI only honors the last one, so the most basic button, "Import Files", silently stopped working. It went unnoticed for six weeks because the newer import options still worked and none of my tests checked that the picker actually opened. I found it by tapping the button on a fresh install while taking App Store screenshots. The fix was one file picker that is told which kind of import to run, plus a test for it. The lesson: test the first thing a brand-new user does.
</details>

<details>
<summary><b>An equalizer that didn't really equalize</b></summary>

<br/>

The first EQ only worked by downloading each song and then playing it through Apple's `AVAudioEngine`, a second playback path that was slow and fragile. I replaced it with a real-time audio tap (`MTAudioProcessingTap`) on the normal player, hosting Apple's 10-band EQ unit. That made the EQ apply instantly, removed the download step, kept seeking working normally, and deleted about half of the player code.
</details>

<details>
<summary><b>Server bugs found in a self-audit</b></summary>

<br/>

Before letting anyone else run the server, I audited it and fixed four bugs: an off-by-one in reading client IP addresses, partial downloads leaking disk space, a cache eviction that could starve, and a cache index that could corrupt.
</details>

## Reflections and next steps

**What I learned.** Building a real app taught me more than any assignment, because nobody tells you which parts matter. Most of my time didn't go to features. It went to the boring things that make an app trustworthy: not losing someone's queue, handling a dropped connection, and making the first-time experience actually work.
<!-- EUGENE: rewrite this in your own voice. This is what graders read for reflection and personality. -->

**Next steps.**
- Publish Aria on the App Store, so people don't need Xcode to install it.
- Add offline downloads for Subsonic servers.
- Get feedback from real users beyond my friends.

**Get involved.** Try it, open an issue, or send a pull request. You can reach me on [LinkedIn](https://linkedin.com/in/eugenevincent) or through [chai-homelab.com](https://chai-homelab.com/contact). Thanks for reading!

## Install

Aria isn't on the App Store yet, so for now you build it yourself. You need:

- A Mac with [Xcode](https://apps.apple.com/app/xcode/id497799835) 26.5 or later
- An Apple ID, added in Xcode under **Settings → Accounts** (a free one works)
- An iPhone on iOS 16.6 or later

Then plug in and unlock your phone, and run:

```sh
git clone https://github.com/evince55/Aria.git
cd Aria
make doctor    # tells you if anything is missing
make install
```

To try it in the simulator instead, with no Apple ID or phone, run `make sim`.

> **With a free Apple ID, the app stops opening after 7 days.** Plug in and run
> `make install` again to renew it. Your music and settings are kept. A paid Apple
> Developer account extends this to a year.

## Add your music

Open **Library**, tap **Import** and choose your files. No server is needed.

## Connect a server

Go to **More → Backend** and choose a server type:

| Server | Enter | Notes |
|---|---|---|
| **Subsonic** (Navidrome, Airsonic, Gonic) | URL, username, password | Offline downloads aren't supported yet |
| **Aria** | URL, API key | [Run your own](docs/SELF-HOSTING.md) |

**Use an `https://` address.** Builds from `make install` may refuse plain `http://`.
To reach a private server, such as one on Tailscale, your phone must also be on that
private network, and the address still needs HTTPS.

## Run your own Aria server

The Aria server uses [yt-dlp](https://github.com/yt-dlp/yt-dlp) to search and stream
audio from YouTube, and it powers Ask Your Library. On a computer at home with Docker:

```sh
git clone https://github.com/evince55/Aria.git
cd Aria/backend
./setup.sh
docker compose up -d --build
```

Run it on a home connection, because YouTube may block rented servers. You also need
a domain on Cloudflare for HTTPS, and you're responsible for following the terms of
any service you use it with. The [self-hosting guide](docs/SELF-HOSTING.md) covers
each step.

## Develop

Run the tests with `make test` and `python3 -m pytest backend/tests`. See
[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) for architecture and setup, and
[docs/DEPLOYMENT.md](docs/DEPLOYMENT.md) for releases.

## License

[MIT](LICENSE)
