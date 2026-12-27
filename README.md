# Playdrop for iPhone

Playdrop uses the official [yt-dlp](https://github.com/yt-dlp/yt-dlp) Python package on the phone. It needs iOS 17 or newer. No companion server or API key is required.

## Daily refresh and updates

[Set up a second iPhone](Setup.md) · [Download Playdrop Care](https://github.com/hmantis38/Playdrop/releases/latest/download/Playdrop-Care.shortcut)

Playdrop Care uses LocalDevVPN and SideStore’s Refresh All Apps and Install IPA actions. Set a daily automation on the iPhone. The first run, expired sign-in, changed app identifiers or iOS permission prompts can require attention. Playdrop Settings offers a reminder after four days without a completed update check.

## Install with SideStore

1. Finish [SideStore setup](https://docs.sidestore.io/docs/installation/install.html) if necessary. Keep its required local VPN connected for installation and refresh.
2. In SideStore, open **Sources**, tap **+**, and paste this source URL.

   ```text
   https://github.com/hmantis38/Playdrop/releases/latest/download/source.json
   ```

3. Find Playdrop in SideStore and install or update it. Use your original signing account. If your manual install isn’t linked, install the latest version from the source over your existing copy.
4. Open Playdrop and choose **Browse**. Refresh the app in SideStore before it expires. Refreshing a signature is separate from installing a new version.

You can also download the [latest IPA](https://github.com/hmantis38/Playdrop/releases/latest/download/Playdrop.ipa), save it to Files and choose it in **My Apps → +**. Then open **Playdrop → Settings → Add source to SideStore** to subscribe.

For updates, install over the existing copy using the same account and identifier. Deleting the app deletes its local library. Save important files elsewhere first using the video's **••• → Share file**.

## Watch and organize

- In **Browse**, search or paste a YouTube link. Open a video, tap the red **Download** button below the site, choose a quality and destination, then confirm. Use only videos you own or have permission to save.
- **Settings** starts at up to 720p. Choose a different default and an optional limit for videos longer than 60 minutes. A choice made for a single download overrides both. If no compatible stream fits the limit, try a higher limit or Best available.
- Video downloads use Wi-Fi only. If you are on cellular or a Personal Hotspot that iOS marks expensive, tap **Queue for Wi-Fi**. Browsing and online playback still use your normal network settings.
- Once a transfer starts, you can lock the phone or switch apps. iOS manages the background transfers. Playdrop prepares up to four videos at a time. iOS decides when to wake the app to prepare more links or merge finished audio and video. If an item stays queued or ready to finish, reopen Playdrop. Combining separate tracks temporarily needs room for the tracks and the finished video.
- Avoid swiping Playdrop away. [Apple cancels background transfers on force quit](https://developer.apple.com/documentation/foundation/urlsessionconfiguration/background(withidentifier:)). Open Playdrop again to recover queued videos. An interrupted track may restart. Tap **Try again** if the source link expires and automatic retries fail.
- Under **Downloads**, tap **+ → New folder**. Use a video's **••• → Move to** to organize it. Hold a folder chip to rename or remove it. Removing a folder keeps its videos. Search by title or channel and sort by newest or title.
- Choose **Downloads → Videos → Select** to select multiple videos or all current search results. Move them to a new or existing folder, add them to a playlist, or confirm deletion. Deleting a download also clears its playlist entries.
- Open **Downloads → Playlists** to create a playlist. Tap **+** inside one to add videos, **Edit** to reorder or remove entries, and **Play all** for continuous playback. Swipe or hold a playlist to rename or delete it. Removing a playlist or one of its entries keeps the downloaded files.
- Tap a saved video to play. Tap once for controls. Double-tap the left or right side to jump five seconds. Use the speed button for 0.5× through 2× and the moon for a 5–90 minute sleep timer. Drag the red timeline to see a local frame preview and timestamp, then release to seek. Closing the player saves your position.
- Tilt your phone sideways even with Portrait Orientation Lock enabled. Tap the rotate icon to switch manually. Tap **Auto** to resume following the phone. This affects only the offline player. Tilt readings stay on the phone and stop when you exit playback.

## Rebuild a collection

[YouTube Help](https://support.google.com/youtube/answer/7381437?hl=en) explains that Premium offline files are encrypted. Playdrop cannot read that cache or automatically discover your Downloads list.

- **From a playlist** — Add videos you can download to a YouTube playlist. Open its playlist URL in Browse and scroll to load the rows. Tap **Review links**, review the list and confirm. Only loaded rows are included. YouTube page changes may affect link detection.
- **From links** — Choose **Downloads → + → Paste links** and paste one or more video URLs. Duplicate video IDs are skipped. These are fresh internet downloads.
- **From Files** — Choose **Downloads → + → Import videos** and select multiple playable MP4, MOV or M4V files. Open a folder before importing to save directly into it.

## Compatibility and privacy

The custom controls apply to offline videos. YouTube controls playback on its website. Browsing uses WebKit. The downloader uses a separate session without the browser's cookies. Private, age-restricted, DRM-protected, live and sign-in-required content may be unavailable. YouTube may also restrict requests or change its site.

The app selects direct HTTPS H.264 MP4 video with AAC audio. It combines separate tracks using AVFoundation without re-encoding. Best available is limited to those formats. The app contacts YouTube and its media hosts for browsing, thumbnails and transfers. Files and the library are stored locally. Internet downloads are excluded from device backup. Files you import may be included in normal iOS backups.

## Updates

**Settings → Check for Updates** checks the Playdrop source and the latest stable yt-dlp release on GitHub. You can turn off automatic daily checks in Settings. **Version history** shows the installed build and release notes. New app builds include the downloader. Compatible downloader-only updates use the two exact wheels checked by the release workflow. Playdrop verifies the GitHub and PyPI digests, stages both locally, and checks the hashes again before Python imports them. Staging is restricted to the same app revision. If the new package fails to load, Playdrop falls back to its bundled copy and requests the full build on the next check. The launch toggle and Shortcuts automation are independent. Disable both to stop automatic checks.

The [release workflow](https://github.com/hmantis38/Playdrop/actions/workflows/release.yml) runs on app changes and checks PyPI daily at 09:23 UTC. It pairs stable yt-dlp with its required yt-dlp-ejs package, checks wheel hashes and builds on a GitHub-hosted Mac when a release is needed. It verifies the IPA and runs offline tests before publishing a versioned IPA, icon and source file together. Releases retain previous version entries. Incompatible dependency changes can require a code fix. If GitHub pauses the schedule after extended inactivity, open Actions, enable the workflow and use **Run workflow**.

## Build and test

Use a Mac with Xcode, its iPhone SDK, and Python 3. Run `./Build Playdrop.command` or `bash Scripts/build.sh`. The first build downloads checksum-pinned Python and wheel packages. The build uses the command-line Swift and Objective-C compilers and ad hoc signing. SideStore supplies device provisioning.

- `Scripts/prepare.py` embeds the iOS arm64 slice of [BeeWare Python Apple Support](https://github.com/beeware/Python-Apple-support), the Python standard library, yt-dlp, [yt-dlp-ejs](https://github.com/yt-dlp/ejs) and certifi. The corresponding package license files are included in the app.
- `App/Bridge.m` connects Python to Swift and evaluates the JavaScript helper inside a fresh JavaScriptCore context. There is no remote script package update mechanism.
- `swift Scripts/Icon.swift Art` regenerates the original home-screen icon.
- After building, run `bash Tests/check.sh` with Python 3.11 or newer along with `python3 Tests/test_release.py` and `python3 Tests/check_ipa.py`. The tests use local fixtures. They do not install the app or contact YouTube.
