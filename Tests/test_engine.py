"""Exercise the installed wheel and the iOS adapter without contacting YouTube."""
import json
import sys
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

    def test_resolve_only(self):
        tracks = [dict(f, http_headers={'User-Agent': 'Example', 'Cookie': 'secret', 'Range': 'bytes=0-99',
                                        'Authorization': 'private', 'Origin': 'broken\r\nheader'}) for f in info['formats']]
        with patch.object(engine.yt_dlp.YoutubeDL, 'extract_info', return_value=dict(info, formats=tracks)) as extract, \
                patch.object(engine.yt_dlp.YoutubeDL, 'dl', side_effect=AssertionError('No Python video downloads')):
            req = dict(videoID=info['id'], quality=720, longQuality=-1)
            result = json.loads(engine.run(json.dumps(req)))
            self.assertEqual(len(result['tracks']), 2, result)
            self.assertEqual(result['tracks'][0]['headers'], {'User-Agent': 'Example'})
            self.assertEqual(result['tracks'][1]['url'], audio['url'])
            extract.assert_called_once_with('https://www.youtube.com/watch?v=' + info['id'], download=False)
            req['longQuality'] = 360
            self.assertEqual(len(json.loads(engine.run(json.dumps(req)))['tracks']), 1)

    def test_wifi_binding(self):
        import engine_loader
        from unittest.mock import Mock
        sock = Mock(family=30)
        sock.fileno.return_value = 42
        native.bind_wifi = Mock(side_effect=OSError('Waiting for Wi-Fi'))
        engine_loader.wifi_only('socket.__new__', (sock,))
        native.bind_wifi.assert_not_called()
        with self.assertRaises(OSError):
            engine_loader.wifi_only('socket.connect', (sock, ('::1', 443)))
        native.bind_wifi.assert_called_once_with(42, 30)

    def test_no_arbitrary_urls(self):
        self.assertIn('Invalid', engine.run('{"videoID":"https://example.test"}'))


if __name__ == '__main__':
    unittest.main()
