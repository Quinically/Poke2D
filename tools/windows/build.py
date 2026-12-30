"""Compatibility entry point for the original Windows release command."""
from pathlib import Path
import runpy

if __name__ == '__main__':
    runpy.run_path(str(Path(__file__).resolve().parents[1] / 'build_desktop.py'), run_name='__main__')
