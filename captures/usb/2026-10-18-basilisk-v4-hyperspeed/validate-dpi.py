#!/usr/bin/env python3
"""Explicitly scoped live DPI table check; journal before writes, exact restore."""
from capture_scope import CaptureScope
from pathlib import Path
import re
import subprocess
import sys

PROBE = Path('OpenSnek/.build/debug/OpenSnekProbe').resolve()
scope = CaptureScope('00ea')
DEVICE = scope.device_id
JOURNAL = scope.journal
SCHEMA = 'v4-receiver-dpi-2'

def command(cls, cmd, size, args):
    if subprocess.run(['pgrep', '-f', '/OpenSnek.app/Contents/MacOS/OpenSnek'], capture_output=True).returncode == 0:
        raise RuntimeError('Stop app and service first')
    result = subprocess.run([str(PROBE), *scope.probe_args(), '--pid', '0x00ea',
                             '--class', hex(cls), '--cmd', hex(cmd), '--size', hex(size),
                             '--args', ','.join(f'{b:02x}' for b in args)],
                            text=True, capture_output=True, timeout=15)
    print(result.stdout, end='', flush=True)
    if result.returncode or DEVICE not in result.stdout:
        raise RuntimeError('Exact device unavailable: ' + result.stderr)
    match = re.search(r'response\[90\]: ([0-9a-f ]+)', result.stdout)
    if not match:
        raise RuntimeError('Missing response')
    response = bytes.fromhex(match[1])
    if len(response) != 90 or response[5] != size or response[0] != 2 or response[6:8] != bytes([cls, cmd]):
        raise RuntimeError('Command rejected or timed out')
    return response[8:8+size]

def read_table():
    data = command(4, 0x86, 38, [0])
    if data[0] != 0 or data[2] != 5 or len(set(data[3::7])) != 5:
        raise RuntimeError('Unexpected baseline table layout')
    return data

def validate_originals(originals):
    if any(len(data) != length or data[0] != target for data, length, target in zip(originals, (38, 7, 38, 7), (0, 0, 1, 1))):
        raise ValueError("Invalid DPI recovery payload")


def restore(journal):
    originals = [bytes.fromhex(journal[key]) for key in ("table", "scalar", "persistent_table", "persistent_scalar")]
    validate_originals(originals)
    original, scalar, persistent, persistent_scalar = originals
    scope.begin_restore(journal)
    if command(4, 0x86, 38, [1]) != persistent or command(4, 0x85, 7, [1]) != persistent_scalar:
        command(4, 6, 38, persistent)
        command(4, 5, 7, persistent_scalar)
    command(4, 6, 38, original)
    command(4, 5, 7, scalar)
    if (read_table() != original or command(4, 0x85, 7, [0]) != scalar
            or command(4, 0x86, 38, [1]) != persistent
            or command(4, 0x85, 7, [1]) != persistent_scalar):
        raise RuntimeError('RESTORE FAILED: retain journal for exact recovery')
    journal['phase'] = 'restored'
    scope.save(journal)
    print('Exact original live table and scalar restored and verified.')

if scope.recover:
    restore(scope.load(SCHEMA))
    sys.exit(0)
if JOURNAL.exists():
    raise RuntimeError('Use a new journal path; existing recovery data must be retained')
if subprocess.run(['pgrep', '-f', '/OpenSnek.app/Contents/MacOS/OpenSnek'], capture_output=True).returncode == 0:
    raise RuntimeError('Stop OpenSnek app and service first')
original = read_table()
scalar = command(4, 0x85, 7, [0])
persistent = command(4, 0x86, 38, [1])
persistent_scalar = command(4, 0x85, 7, [1])
validate_originals((original, scalar, persistent, persistent_scalar))
journal = dict(schema=SCHEMA, device_id=DEVICE, serial=scope.serial, phase='prepared', table=original.hex(), scalar=scalar.hex(),
               persistent_table=persistent.hex(), persistent_scalar=persistent_scalar.hex())
scope.save(journal, new=True)
try:
    changed = bytearray(original)
    changed[1] = changed[3]  # Resolve active token from the original first row ID.
    changed[4:10] = bytes.fromhex('03e803e803e8')
    command(4, 6, 38, changed)
    if read_table() != changed:
        raise RuntimeError('Changed table did not read back exactly')
    active_scalar = command(4, 0x85, 7, [0])
    if active_scalar[1:5] != bytes.fromhex('03e803e8'):
        raise RuntimeError('Scalar DPI does not match active changed stage')
    journal['changed_readback'] = changed.hex()
    changed[1] = changed[31]  # Last original row ID, not an assumed index.
    command(4, 6, 38, changed)
    if read_table() != changed:
        raise RuntimeError('Active-stage-only transition did not read back')
    journal['active_transition_readback'] = changed.hex()
    journal['result'] = 'pass'
finally:
    restore(journal)
