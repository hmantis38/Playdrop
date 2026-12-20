"""Exercise the installed wheel and the iOS adapter without contacting YouTube."""
import json
from pathlib import Path
import sys
import tempfile
import types
import unittest
from unittest.mock import patch

native = types.ModuleType('playdrop_native')
sys.modules['playdrop_native'] = native
import engine


def stream(height, combined=False):
    return dict(height=height, url='https://example.test/video', protocol='https',
                vcodec='avc1.4d', acodec='mp4a.40.2' if combined else 'none',
                ext='mp4', tbr=height, format_id=str(height))


audio = dict(url='https://example.test/audio', protocol='https', ext='m4a',
             acodec='mp4a.40.2', vcodec='none', tbr=128, format_id='140')
info = dict(duration=3601, formats=[stream(360, True), stream(720), stream(1080), audio],
            title='Test', channel='Fixture', id='12345678901')


class EngineTests(unittest.TestCase):
    def test_hour_boundary(self):
        self.assertEqual(engine.select(info, 720, 360), [stream(360, True)])
        self.assertEqual(engine.select(dict(info, duration=3600), 720, 360), [stream(720), audio])

    def test_best_or_override(self):
        self.assertEqual(engine.select(info, 0, -1), [stream(1080), audio])
        self.assertEqual(engine.select(info, 480, -1), [stream(360, True)])
        self.assertEqual(engine.select(info, 360, 0), [stream(1080), audio])

    def test_unavailable(self):
        for data in [dict(info, is_live=True), dict(info, formats=[stream(720)]),
                     dict(info, formats=[dict(stream(360, True), has_drm=True)]),
                     dict(info, formats=[dict(stream(720, True), vcodec='vp9')])]:
            with self.assertRaises(ValueError):
                engine.select(data, 720, -1)
        with self.assertRaises(ValueError):
            engine.select(info, 144, -1)

    def test_runtime(self):
        with engine.yt_dlp.YoutubeDL(engine._options()) as ydl:
            ie = ydl.get_info_extractor('Youtube')
            ie.initialize()
            apple = ie._jsc_director.providers['Apple']
            self.assertTrue(apple.is_available())
            self.assertIn('console.log', apple._construct_stdin('', False, []))

    def test_download_adapter(self):
        events = []
        native.progress = lambda title, amount: events.append((title, amount)) or True
        def fake_dl(ydl, path, fmt):
            Path(path).write_bytes(b'fixture')
            for hook in ydl._progress_hooks:
                hook(dict(status='finished', total_bytes=7, downloaded_bytes=7))
            return True, True
        with tempfile.TemporaryDirectory() as work, patch.object(engine.yt_dlp.YoutubeDL, 'extract_info', return_value=info), \
                patch.object(engine.yt_dlp.YoutubeDL, 'dl', fake_dl):
            req = dict(videoID=info['id'], directory=work, quality=720, longQuality=-1)
            result = json.loads(engine.run(json.dumps(req)))
            self.assertTrue(result['separate'], result)
            self.assertEqual(sorted(p.name for p in Path(work).iterdir()), ['audio.m4a', 'video.mp4'])
            self.assertEqual(events[-1], ('Test', 1.0))
            native.progress = lambda *_: False
            self.assertIn('Cancelled', engine.run(json.dumps(req)))

    def test_no_arbitrary_urls(self):
        self.assertIn('Invalid', engine.run('{"videoID":"https://example.test"}'))


if __name__ == '__main__':
    unittest.main()
