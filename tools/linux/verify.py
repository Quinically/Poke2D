"""Smoke-test the extracted x64 archive with no system Node or Godot on PATH."""
import os
from pathlib import Path
import re
import socket
import subprocess
import tarfile
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]


def check(folder):
    with tarfile.open(ROOT / 'dist/Poke2D-Linux-x64.tar.gz') as archive:
        archive.extractall(folder, filter='data')
    package = folder / 'Poke2D'
    play = package / 'Play'
    log = folder / 'state/Poke2D/launch.log'
    env = dict(HOME=str(folder), PATH='/nonexistent', XDG_STATE_HOME=str(folder / 'state'),
               XDG_DATA_HOME=str(folder / 'data'), LANG='C.UTF-8')
    opts = dict(cwd=folder, env=env)
    for executable in [play, package / 'Game/node', package / 'Game/Poke2D']:
        if not os.access(executable, os.X_OK):
            raise RuntimeError(f'Missing execute permission on {executable}')
    # Test an actual fresh start, a second launch and both battle types.
    with subprocess.Popen([play, '--headless', '--max-fps', '60', '--quit-after', '720'], **opts) as game:
        deadline = time.monotonic() + 15
        while time.monotonic() < deadline and game.poll() is None:
            output = log.read_text() if log.exists() else ''
            match = re.search(r'sidecar listening on http://127.0.0.1:(\d+)', output)
            if match:
                port = int(match[1])
                break
            time.sleep(0.1)
        else:
            raise RuntimeError(log.read_text() if log.exists() else 'No launch log')
        duplicate = subprocess.run([play, '--headless', '--quit'], **opts, timeout=5,
                                   stderr=subprocess.PIPE, text=True, check=True)
        if 'already running' not in duplicate.stderr:
            raise RuntimeError('Duplicate launch was not blocked')
        for test in ['integration.mjs', 'wild-integration.mjs']:
            subprocess.run([package / 'Game/node', ROOT / 'tests' / test], check=True,
                           cwd=folder, env=dict(env, POKE_SIDECAR_URL=f'http://127.0.0.1:{port}'), timeout=15)
        if game.wait(timeout=25) or "start menu ready" not in log.read_text() or 'ERROR:' in log.read_text():
            raise RuntimeError(log.read_text())
    with socket.socket() as probe:
        if probe.connect_ex(('127.0.0.1', port)) == 0:
            raise RuntimeError('Server still listening after the game closed')
    # The single-instance lock must be released on exit.
    subprocess.run([play, '--headless', '--fixed-fps', '60', '--', '--story-test'],
                   check=True, timeout=20, **opts)
    if 'STORYTEST PASS' not in log.read_text() or 'ERROR:' in log.read_text():
        raise RuntimeError(log.read_text())
    print('LINUX PACKAGE PASS')


if __name__ == '__main__':
    with tempfile.TemporaryDirectory(prefix='Poke2D linux test ') as tmp:
        check(Path(tmp))
