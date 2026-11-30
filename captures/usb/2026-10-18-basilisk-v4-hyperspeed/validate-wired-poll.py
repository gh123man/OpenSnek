#!/usr/bin/env python3
"""Exact wired-device polling check. Never routes to the receiver or another mouse."""
from capture_scope import CaptureScope
from pathlib import Path
import re
import subprocess
import sys

PROBE = Path('OpenSnek/.build/debug/OpenSnekProbe').resolve()
scope = CaptureScope('00eb')
DEVICE = scope.device_id
JOURNAL = scope.journal
SCHEMA = 'v4-wired-poll-2'

def command(cmd, args):
    if subprocess.run(['pgrep', '-f', '/OpenSnek.app/Contents/MacOS/OpenSnek'], capture_output=True).returncode == 0:
        raise RuntimeError('Stop app and service first')
    print(f'00:{cmd:02x} args={bytes(args).hex()}', flush=True)
    result = subprocess.run([str(PROBE), *scope.probe_args(), '--pid', '0x00eb', '--class', '0',
                             '--cmd', hex(cmd), '--size', '2',
                             '--args', ','.join(f'{b:02x}' for b in args)],
                            text=True, capture_output=True, timeout=15)
    print(result.stdout, end='', flush=True)
    match = re.search(r'response\[90\]: ([0-9a-f ]+)', result.stdout)
    if result.returncode or DEVICE not in result.stdout or not match:
        raise RuntimeError('Exact wired device unavailable')
    response = bytes.fromhex(match[1])
    if len(response) != 90 or response[0] != 2 or response[6:8] != bytes([0, cmd]):
        raise RuntimeError('Command rejected or timed out')
    return response


def read(target):
    response = command(0xC0, [target, 0])
    if response[8] != target or response[9] not in (1, 2, 4, 8, 16, 32, 64):
        raise RuntimeError('Unrecognised polling response')
    return response[9]


def snapshot():
    return [read(0), read(1)]



def restore(journal):
    originals = journal['original']
    if len(originals) != 2 or any(value not in (1, 2, 4, 8, 16, 32, 64) for value in originals):
        raise RuntimeError('Invalid recovery payload')
    scope.begin_restore(journal)
    errors = []
    for target in (1, 0):
        try:
            command(0x40, [target, originals[target]])
        except Exception as error:
            errors.append(str(error))
    if errors or snapshot() != originals:
        raise RuntimeError('RESTORE FAILED; retain journal: ' + '; '.join(errors))
    journal['phase'] = 'restored'
    scope.save(journal)
    print('PASS: exact original polling values restored and verified on both targets.')


if scope.recover:
    journal = scope.load(SCHEMA)
    restore(journal)
    sys.exit(0)
if JOURNAL.exists():
    raise RuntimeError('Use a new journal path; retain existing recovery data')
journal = dict(schema=SCHEMA, device_id=DEVICE, serial=scope.serial, phase='prepared', original=snapshot(), results=[])
scope.save(journal, new=True)
try:
    for target in (0, 1):
        for hz, raw in ((125, 64), (250, 32), (500, 16), (1000, 8)):
            print(f'CHECK target={target} hz={hz}', flush=True)
            command(0x40, [target, raw])
            if read(target) != raw:
                raise RuntimeError('Changed polling value did not read back')
            journal['results'].append(dict(target=target, hz=hz, snapshot=snapshot()))
            scope.save(journal)
    journal['result'] = 'pass'
finally:
    restore(journal)
