# High-quality YouTube videos

**Languages:** [English](youtube.md) | [Português (Brasil)](youtube.pt-BR.md)

> Available on **Android**. On iOS the app works as before.

## Why this exists

YouTube stores most videos with the **picture and the sound in separate
files**. Many videos, especially Shorts with automatic dubbing, have no version
with both together at all.

The app used to download only those combined versions. As a result:

- some videos could not be downloaded at all (it showed *"Não foi possível
  carregar a mídia"*, "could not load the media");
- the ones that worked were at most **360p**.

The app now downloads the picture and the sound separately and **joins them**
on the phone into a single MP4 file.

## What it is for

- Downloading YouTube videos and Shorts at up to **1080p**.
- Downloading videos that used to fail.
- Downloading only the **audio** (an M4A file).

The video uses a format that opens almost anywhere: the gallery, WhatsApp,
Telegram and other apps. The audio is always the video's **original** track,
never an automatic dub.

## How to use it

1. Paste the video's link into the app and tap **Buscar** (Search), or share
   the video from the YouTube app to Video Downloader.
2. Choose how to download:
   - **Compartilhamento rápido (MP4)** (quick share) downloads the best quality
     (up to 1080p) and opens the share sheet.
   - Tap the video to open the preview and pick an option: **1080p**,
     **720p**, **480p**… or **Áudio** (audio). Each option shows its
     approximate size (for example *~17 MB*).
3. Follow the progress on the **Downloads** screen. To stop, tap **Cancelar**
   (Cancel).

### What happens during the download

The app downloads the picture first, then the sound, and finally joins them.
During that last step the progress bar stays near the end for a few seconds;
that is normal.

The **first** video download after installing the app takes a few extra
seconds, because the app sets up the tool that joins picture and sound.

## Frequently asked questions

### Why 1080p at most?

Above 1080p YouTube only offers formats that many apps (such as WhatsApp and
some galleries) cannot open. Capping at 1080p makes sure the file works
wherever you share it.

### Why is the app bigger?

The app now includes the tool that joins picture and sound (ffmpeg), so the
installer grew from about 27 MB to about 60 MB.

### The download stopped or failed

- Check your connection and try again. If the connection drops, the app gives
  up after 30 seconds without a response instead of waiting forever.
- The app updates the tool that reads YouTube by itself, once a day. If a
  video fails today, try again later.
- If the error keeps happening, send the report from **Settings > Debug
  reports**.

## Responsible use

Download and share only videos you are allowed to use. Respect YouTube's terms
of use and the creators' rights.
