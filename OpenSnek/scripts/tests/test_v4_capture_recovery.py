"""Exercise the V4 recovery entry points without a HID manager or Bluetooth radio."""
import contextlib
import io
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[3]
USB = ROOT / "captures/usb/2026-10-18-basilisk-v4-hyperspeed"
BLE = ROOT / "captures/ble/2026-10-18-basilisk-v4-hyperspeed"
UUID = "00000000-0000-4000-8000-000000000158"
HID = "068e:00ec:00000001:bluetooth-hid"


def execute(script, args, run):
    with patch.object(sys, "argv", [str(script), *map(str, args)]), patch.object(sys, "path", [str(script.parent), *sys.path]), patch.object(subprocess, "run", run), contextlib.redirect_stdout(io.StringIO()):
        runpy.run_path(str(script), run_name="__main__")


class V4CaptureRecoveryTests(unittest.TestCase):
    def test_usb_recovery_rejects_wrong_serial_before_any_raw_exchange(self):
        for script, archived, schema in [
            ("validate-dpi.py", "dpi-restored.json", "v4-receiver-dpi-2"),
            ("validate-lighting.py", "lighting-effects-restored.json", "v4-lighting-2"),
            ("validate-wired-poll.py", "wired-poll-restored.json", "v4-wired-poll-2"),
        ]:
            with self.subTest(script=script), tempfile.TemporaryDirectory() as folder:
                data = json.loads((USB / archived).read_text())
                data.update(schema=schema, serial="original")
                journal = Path(folder) / "restore.json"
                journal.write_text(json.dumps(data))

                def stopped(cmd, **kwargs):
                    self.assertEqual(cmd[0], "pgrep")
                    return subprocess.CompletedProcess(cmd, 1)

                with self.assertRaisesRegex(ValueError, "serial"):
                    execute(USB / script, [journal, "--recover", "--device-id", data["device_id"], "--serial", "replacement"], stopped)

    def test_usb_restore_uses_pinned_command_despite_stale_temp_and_failed_status_save(self):
        with tempfile.TemporaryDirectory() as folder:
            device = "1532:00eb:00000001:usb"
            journal = Path(folder) / "restore.json"
            journal.write_text(json.dumps(dict(schema="v4-wired-poll-2", device_id=device, serial="original", original=[8, 16])))
            journal.with_suffix(".tmp").touch()
            registers = [64, 32]
            writes = []

            def probe(cmd, **kwargs):
                if cmd[0] == "pgrep":
                    return subprocess.CompletedProcess(cmd, 1)
                self.assertEqual(cmd[1:6], ["usb-scoped-raw", "--device-id", device, "--serial", "original"])
                opcode = int(cmd[cmd.index("--cmd") + 1], 16)
                target, value = bytes.fromhex(cmd[cmd.index("--args") + 1].replace(",", " "))
                if opcode == 0x40:
                    writes.append(target)
                    registers[target] = value
                response = bytes([2, 0, 0, 0, 0, 2, 0, opcode, target, registers[target]] + [0] * 80)
                return subprocess.CompletedProcess(cmd, 0, stdout=f"{device}\nresponse[90]: {response.hex(' ')}\n")

            replace = os.replace
            failures = [True]

            def fail_once(src, dest):
                if failures:
                    failures.pop()
                    raise OSError("simulated journal error")
                return replace(src, dest)

            with patch("os.replace", fail_once), contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit) as exit_status:
                execute(USB / "validate-wired-poll.py", [journal, "--recover", "--device-id", device, "--serial", "original"], probe)
            self.assertEqual(exit_status.exception.code, 0)
            self.assertEqual(writes, [1, 0])
            self.assertEqual(registers, [8, 16])
            self.assertEqual(json.loads(journal.read_text())["phase"], "restored")

    def test_ble_recovery_pins_each_exchange_and_rejects_replacement(self):
        with tempfile.TemporaryDirectory() as folder:
            data = json.loads((BLE / "parity-restored.json").read_text())
            data.update(schema="v4-ble-parity-2", device_id=HID, peripheral_id=UUID)
            journal = Path(folder) / "restore.json"
            journal.write_text(json.dumps(data))
            keys = {"05820000": "threshold", "1083000a": "effect0", "1083010a": "effect1", "1085000a": "brightness0", "1085010a": "brightness1"}
            raw_commands = []
            connected = UUID

            def probe(cmd, **kwargs):
                if cmd[1] == "bt-profile-hid-watch":
                    out = f"candidate[0] {HID} vid=0x068e pid=0x00ec"
                elif cmd[1] == "bt-info":
                    out = f'bt peripheral name="BSK V4 HS" id={connected}\n'
                else:
                    self.assertEqual(cmd[2:4], ["--peripheral-id", UUID])
                    raw_commands.append(cmd[1])
                    if cmd[1] == "bt-scoped-raw-read":
                        payload = bytes.fromhex(data["originals"][keys[cmd[cmd.index("--key") + 1]]])
                        out = f"payload[{len(payload)}]: {payload.hex(' ')}\n"
                    else:
                        self.assertEqual(cmd[1], "bt-scoped-raw-write")
                        out = "ack status=0x02"
                return subprocess.CompletedProcess(cmd, 0, stdout=out, stderr="")

            args = ["--recover", "--device-id", HID, "--peripheral-id", UUID, "--probe", "fake", "--journal", journal]
            execute(BLE / "validate-parity.py", args, probe)
            self.assertEqual(raw_commands, ["bt-scoped-raw-write"] * 5 + ["bt-scoped-raw-read"] * 5)
            connected = "00000000-0000-4000-8000-000000000159"
            raw_commands.clear()
            with self.assertRaisesRegex(RuntimeError, "selected"):
                execute(BLE / "validate-parity.py", args, probe)
            self.assertEqual(raw_commands, [])
