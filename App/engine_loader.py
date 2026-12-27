"""Select immutable verified wheels once, before the first download of this process."""
import hashlib
import importlib
import json
from pathlib import Path
import re
import sys

import playdrop_native


def version(value):
    if not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', value):
        raise ValueError('Invalid version')
    return tuple(map(int, value.split('.')))


def load(root, revision, bundled):
    pointer = root / 'active.json'
    original = sys.path[:]
    previous = set(sys.modules)
    raw = digest = None
    try:
        if pointer.is_file():
            raw = pointer.read_bytes()
            metadata = json.loads(raw)
            if metadata['commit'] == revision and version(metadata['engine']) > version(bundled):
                digest = metadata['sha256']
                if not re.fullmatch('[0-9a-f]{64}', digest):
                    raise ValueError('Invalid directory')
                wheels = metadata['wheels']
                if [item['name'] for item in wheels] != ['yt-dlp', 'yt-dlp-ejs']:
                    raise ValueError('Invalid wheel set')
                paths = []
                for item in wheels:
                    version(item['version'])
                    filename = item['name'].replace('-', '_') + '-' + item['version'] + '-py3-none-any.whl'
                    wheel = root / digest / filename
                    if hashlib.sha256(wheel.read_bytes()).hexdigest() != item['sha256']:
                        raise ValueError('Invalid package')
                    paths.append(str(wheel))
                sys.path[:0] = paths
                engine = importlib.import_module('engine')
                from yt_dlp.version import __version__
                import yt_dlp_ejs
                if (version(__version__) != version(metadata['engine']) or
                        not engine.yt_dlp.__file__.startswith(paths[0] + '/') or
                        not yt_dlp_ejs.__file__.startswith(paths[1] + '/')):
                    raise ImportError('Unexpected engine')
                return engine
    except Exception:
        sys.path[:] = original
        for name in set(sys.modules) - previous:
            if name.split('.')[0] in ('yt_dlp', 'yt_dlp_ejs', 'engine'):
                sys.modules.pop(name, None)
        try:
            if raw is not None and pointer.read_bytes() == raw:
                if isinstance(digest, str):
                    (root / 'rejected').write_text(digest)
                pointer.unlink()
        except OSError:
            pass
    return importlib.import_module('engine')


def wifi_only(event, args):
    if event == 'socket.connect':
        sock = args[0]
        playdrop_native.bind_wifi(sock.fileno(), int(sock.family))


if hasattr(playdrop_native, 'engine_root'):
    sys.addaudithook(wifi_only)
    run = load(Path(playdrop_native.engine_root), playdrop_native.revision, playdrop_native.bundled).run
