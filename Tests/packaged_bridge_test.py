#!/usr/bin/env python3
"""Check the app's real bundled bridge in an empty home, without a Claude request."""
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time
import urllib.request
import zipfile


def check_packaged_bridge(app: Path) -> None:
    resources = app / 'Contents/Resources'
    profile = json.loads((resources / 'model-defaults.json').read_text())
    assert set(profile) == {'schemaVersion', 'hiddenModelIDs', 'modelOrder'}
    assert profile['schemaVersion'] == 1
    assert [m for m in profile['modelOrder'] if m.startswith('claude-opus-') and m not in profile['hiddenModelIDs']] == ['claude-opus-5-6']
    archives = sorted(resources.glob('claude-bridge-*.zip'))
    assert archives
    for archive_path in archives:
        architecture = archive_path.stem.removeprefix('claude-bridge-')
        assert architecture in ('arm64', 'x86_64')
        with zipfile.ZipFile(archive_path) as archive:
            required = {'node/bin/node', 'node/LICENSE', 'revision', 'bridge/LICENSE',
                        'bridge/src/server.js', 'bridge/node_modules/ws/LICENSE',
                        'bridge/scripts/install.sh', 'bridge/scripts/uninstall.sh'}
            assert required <= set(archive.namelist())
            routes = json.loads(archive.read('bridge/src/models.json'))
            opus = {m['slug']: m for m in routes if m['slug'].startswith('claude-opus-')}
            assert [slug for slug, model in opus.items() if not model.get('hidden')] == ['claude-opus-5-6']
            assert opus['claude-opus-5-6']['claudeModel'] == 'claude-opus-5-6'
            assert opus['claude-opus-5-5']['claudeModel'] == 'claude-opus-5-5'
            assert archive.read('revision').decode().strip().endswith(f'-{architecture}')
    with tempfile.TemporaryDirectory(prefix='packaged-bridge-') as temporary:
        root = Path(temporary)
        runtime = root / 'runtime'
        home = root / 'home'
        home.mkdir()
        subprocess.run(['/usr/bin/ditto', '-x', '-k',
                        resources / f'claude-bridge-{os.uname().machine}.zip', runtime], check=True)
        node = runtime / 'node/bin/node'
        subprocess.run(['/usr/bin/codesign', '--verify', '--strict', node], check=True)
        with socket.socket() as listener:
            listener.bind(('127.0.0.1', 0))
            port = listener.getsockname()[1]
        environment = {'HOME': str(home), 'PATH': '/usr/bin:/bin:/usr/sbin:/sbin',
                       'CODEX_CLAUDE_BRIDGE_HOME': str(home / 'bridge-state'),
                       'CODEX_CLAUDE_BRIDGE_PORT': str(port)}
        with (root / 'service.log').open('w+') as log:
            process = subprocess.Popen([node, runtime / 'bridge/src/server.js'],
                                       cwd=home, env=environment, stdout=log, stderr=log)
            try:
                for _ in range(50):
                    try:
                        with urllib.request.urlopen(f'http://127.0.0.1:{port}/health', timeout=1) as response:
                            status = json.load(response)
                        break
                    except OSError:
                        if process.poll() is not None:
                            log.seek(0)
                            raise RuntimeError(log.read())
                        time.sleep(0.1)
                else:
                    raise RuntimeError('Bundled bridge did not become healthy')
                assert status['ok']
                assert {'claude-opus-5-6', 'claude-opus-5-5', 'claude-fable-5-2', 'gemini-4-neon'} <= set(status['models'])
                assert not (home / '.codex').exists()
                print('Bundled Node and bridge healthy in an empty home with no package tools on PATH')
            finally:
                if process.poll() is None:
                    process.terminate()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()


if __name__ == '__main__':
    check_packaged_bridge(Path(sys.argv[1]).resolve(strict=True))
