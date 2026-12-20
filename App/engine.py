"""The embedded downloader. All requests are serialized by the Swift queue."""
import json
import re
import time
from pathlib import Path

import playdrop_native
import yt_dlp
from yt_dlp.extractor.youtube.jsc._builtin.ejs import EJSBaseJCP
from yt_dlp.extractor.youtube.jsc.provider import register_provider, JsChallengeProviderError
from yt_dlp.extractor.youtube.pot._provider import BuiltinIEContentProvider


@register_provider
class AppleJCP(EJSBaseJCP, BuiltinIEContentProvider):
    # iOS does not support spawning a command-line JS interpreter.
    PROVIDER_NAME = JS_RUNTIME_NAME = 'JavaScriptCore'

    def is_available(self):
        return self._available

    def _run_js_runtime(self, stdin, /):
        try:
            return playdrop_native.evaluate(stdin)
        except RuntimeError as exc:
            raise JsChallengeProviderError(str(exc)) from exc


def select(info, quality, long_quality):
    if info.get('is_live') or info.get('live_status') in ('is_upcoming', 'post_live'):
        raise ValueError('Wait until this stream is available as a recording.')
    cap = long_quality if (info.get('duration') or 0) > 3600 and long_quality >= 0 else quality
    streams = [f for f in info.get('formats', []) if not f.get('has_drm')
               and f.get('protocol') == 'https' and f.get('url', '').startswith('https://')]
    audio = [f for f in streams if f.get('vcodec') == 'none'
             and f.get('ext') in ('m4a', 'mp4') and str(f.get('acodec')).startswith('mp4a')]
    videos = [f for f in streams if f.get('ext') == 'mp4' and f.get('height')
              and str(f.get('vcodec')).startswith(('avc1', 'h264'))
              and (not cap or f['height'] <= cap)
              and (str(f.get('acodec')).startswith('mp4a') or (f.get('acodec') == 'none' and audio))]
    if not videos:
        hint = ' Try a higher quality limit or Best.' if cap else ''
        raise ValueError('No compatible MP4 with audio was available.' + hint)
    video = max(videos, key=lambda f: (f['height'], f.get('fps') or 0,
                                       f.get('acodec') != 'none', f.get('tbr') or 0))
    if video.get('acodec') != 'none':
        return [video]
    # Prefer the original/default language and stereo on phone speakers.
    sound = max(reversed(audio), key=lambda f: (
        f.get('language_preference') or 0, (f.get('audio_channels') or 2) <= 2,
        f.get('abr') or f.get('tbr') or 0))
    return [video, sound]


def _options():
    return dict(quiet=True, no_warnings=True, noprogress=True, cachedir=False,
                noplaylist=True, js_runtimes={}, remote_components=[],
                format='all', socket_timeout=20, retries=3, extractor_retries=2,
                fixup='never', proxy='', http_chunk_size=9 * 1024 * 1024,
                allow_unplayable_formats=False, color='never')


def download(req):
    video_id = req['videoID']
    if not re.fullmatch(r'[a-zA-Z0-9_-]{11}', video_id):
        raise ValueError('Invalid YouTube video link.')
    with yt_dlp.YoutubeDL(_options()) as ydl:
        info = ydl.extract_info('https://www.youtube.com/watch?v=' + video_id, download=False)
        tracks = select(info, req['quality'], req['longQuality'])
        title = info.get('title') or video_id
        height = tracks[0]['height']
        weights = [t.get('filesize') or t.get('filesize_approx') or (t.get('tbr') or 1) for t in tracks]
        if not all(t.get('filesize') or t.get('filesize_approx') for t in tracks):
            weights = [t.get('tbr') or 1 for t in tracks]
        last = 0

        def progress(status):
            nonlocal last
            now = time.monotonic()
            if now - last < 0.18 and status.get('status') == 'downloading':
                return
            last = now
            total = status.get('total_bytes') or status.get('total_bytes_estimate') or 1
            part = min(1, (status.get('downloaded_bytes') or 0) / total) if total > 1 else 0
            fraction = (sum(weights[:index]) + weights[index] * part) / sum(weights)
            if not playdrop_native.progress(title, fraction):
                raise InterruptedError('Cancelled')

        ydl.add_progress_hook(progress)
        for index, track in enumerate(tracks):
            progress({})
            path = Path(req['directory']) / ('audio.m4a' if index else 'video.mp4')
            ok, _ = ydl.dl(str(path), dict(track, id=video_id, title=title))
            if not ok or not path.is_file():
                raise ValueError('The network transfer did not finish. Try again.')
        return dict(title=title, channel=info.get('channel') or info.get('uploader') or 'YouTube',
                    height=height, separate=len(tracks) == 2)


def run(request):
    try:
        return json.dumps(download(json.loads(request)))
    except Exception as exc:
        error = re.sub(r'https?://\S+', '[link]', str(exc))
        return json.dumps({'error': error[:400] or 'Download failed. Try again.'})
