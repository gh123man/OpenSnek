"""Screenshot verification must reject stale, missing, or changed screenshots."""
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
import sys
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('screenshots', Path(__file__).parents[1] / 'screenshots.py')
screenshots = importlib.util.module_from_spec(spec)
spec.loader.exec_module(screenshots)


class ScreenshotGateTests(unittest.TestCase):
    def test_release_app_is_used_without_rebuilding(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            app = root / 'Release App.app'
            binary = app / 'Contents/MacOS/OpenSnek'
            binary.parent.mkdir(parents=True)
            binary.write_text('#!/bin/sh\nmkdir -p "$2"\nprintf release-render > "$2/desktop.png"\n')
            binary.chmod(0o755)
            output = root / 'screenshots'
            def encode(command, check):
                self.assertEqual(command[0], 'cwebp')
                self.assertEqual(Path(command[-3]).read_text(), 'release-render')
                self.assertEqual(command[-2], '-o')
                Path(command[-1]).write_bytes(b'encoded screenshot')

            with patch.object(sys, 'argv', ['screenshots.py', '--app', str(app), '--output', str(output)]), \
                    patch.object(screenshots, 'sources', return_value={}), \
                    patch.object(screenshots.shutil, 'which', return_value='cwebp'), \
                    patch.object(screenshots.subprocess, 'run', side_effect=encode) as encoder:
                screenshots.main()
                encoder.assert_called_once()
                screenshots.verify(output)
            self.assertEqual((output / 'desktop.webp').read_bytes(), b'encoded screenshot')
            self.assertFalse((output / 'desktop.png').exists())

    def test_source_change_and_image_tampering_are_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory)
            for name in screenshots.NAMES:
                (output / (name + '.webp')).write_bytes(b'test-image')
            images = {p.name: screenshots.digest(p) for p in output.glob('*.webp')}
            (output / 'screenshots.json').write_text(json.dumps({'sources': {'View.swift': 'current'}, 'images': images}))
            with patch.object(screenshots, 'sources', return_value={'View.swift': 'current'}):
                screenshots.verify(output)
                (output / 'desktop.webp').write_bytes(b'changed')
                with self.assertRaises(SystemExit):
                    screenshots.verify(output)
                (output / 'desktop.webp').unlink()
                with self.assertRaises(SystemExit):
                    screenshots.verify(output)
            with patch.object(screenshots, 'sources', return_value={'View.swift': 'changed'}):
                with self.assertRaises(SystemExit):
                    screenshots.verify(output)

    def test_missing_manifest_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaises(SystemExit):
                screenshots.verify(Path(directory))

    def test_incomplete_image_set_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory)
            (output / 'screenshots.json').write_text(json.dumps({'sources': {}, 'images': {}}))
            with patch.object(screenshots, 'sources', return_value={}):
                with self.assertRaisesRegex(SystemExit, 'incomplete'):
                    screenshots.verify(output)
