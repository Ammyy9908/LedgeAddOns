# Haul

Save a video from its link, with yt-dlp.

- **Drop a link** on the notch, or copy it and press **Paste** on the page or widget, or a shortcut you choose in
  Settings. Haul reads the clipboard only then.
- **Pick** Video (up to 1080p, in a form your Mac plays when the site has one), Best quality when the site has something better, or Audio.
- **While it downloads:** how far it is, on the page and beside the notch. Cancel stops it and removes what was there.
- **More than one:** up to 20 wait their turn. One that failed stays in the list, to try again or remove.
- **If Ledge quits,** even in a crash, the list is still there next time. Press Continue to pick up where it stopped.
- **When it's done:** the file is in Downloads and on the shelf. Nothing is replaced, and nothing opens by itself. The
  page lists the last ten, to open or show in Finder.
- **Widget:** what's downloading, or the last file.
- **Settings:** another folder, the shelf on or off, and which yt-dlp and ffmpeg it found.

Only save videos you made, or have permission to keep.

It needs [yt-dlp](https://github.com/yt-dlp/yt-dlp) and [ffmpeg](https://ffmpeg.org), from [Homebrew](https://brew.sh):

```
brew install yt-dlp ffmpeg
```

It uses the copies in `/opt/homebrew/bin` or `/usr/local/bin`, and doesn't install or update them for you.

## What it runs

`yt-dlp` as you, with your access to this Mac: once to look at the link, up to three more times to read that answer for
each choice, and once to download. `yt-dlp` runs `ffmpeg` to join picture and sound, or take the sound out. Your own
yt-dlp settings and plug-ins aren't used. The site sees your Mac's address, as it does in a browser.

Unfinished downloads are kept in this add-on's own folder. The names and places of the last ten videos are kept in its
settings on your Mac until you clear them. Links are kept only for videos that aren't saved yet.

## What it can't do

- YouTube. Its links are refused before yt-dlp runs. A short link from another site that leads to YouTube is refused
  too, after yt-dlp has followed it.
- Copy-protected videos, live ones, and those that need you to sign in.
- Several at the same time, or a whole playlist.
- Every site. Sites change, and yt-dlp catches up in its updates. When one can't be read and your yt-dlp is over a month
  old, the page offers the command to update it.

It doesn't start a download it knows won't fit, and leaves 1 GB free. Not every site says how big a video is.

## Checking it

`swift test` needs neither yt-dlp nor the internet. To try the real one, with videos that are free to share:

```
HAUL_LIVE="https://…" swift test
```
