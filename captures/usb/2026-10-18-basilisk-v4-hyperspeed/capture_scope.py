"""Device identity and durable journal handling shared by the V4 USB captures."""
import argparse
import json
import os
from pathlib import Path
import re
import sys
import tempfile


class CaptureScope:
    def __init__(self, pid):
        parser = argparse.ArgumentParser()
        parser.add_argument("journal", type=Path)
        parser.add_argument("--device-id", required=True)
        parser.add_argument("--serial", required=True)
        parser.add_argument("--recover", action="store_true")
        args = parser.parse_args()
        if not re.fullmatch(rf"1532:{pid}:[0-9a-f]{{8}}:usb", args.device_id) or not args.serial.strip():
            parser.error(f"Expected exact 1532:{pid} USB identity and hardware serial")
        self.journal = args.journal.resolve()
        self.device_id = args.device_id
        self.serial = args.serial
        self.recover = args.recover

    def probe_args(self):
        return ["usb-scoped-raw", "--device-id", self.device_id, "--serial", self.serial]

    def load(self, schema):
        journal = json.loads(self.journal.read_text())
        if (journal.get("schema"), journal.get("device_id"), journal.get("serial")) != (schema, self.device_id, self.serial):
            raise ValueError("Recovery journal does not match schema, device ID and hardware serial")
        return journal

    def save(self, journal, *, new=False):
        with tempfile.NamedTemporaryFile(mode="w", dir=self.journal.parent, delete=False) as stream:
            temp = Path(stream.name)
            try:
                json.dump(journal, stream, indent=2)
                stream.flush()
                os.fsync(stream.fileno())
                if new:
                    os.link(temp, self.journal)  # Publish the complete baseline without replacing an existing one.
                else:
                    os.replace(temp, self.journal)
            finally:
                temp.unlink(missing_ok=True)

    def begin_restore(self, journal):
        journal["phase"] = "restoring"
        try:
            self.save(journal)
        except OSError as error:
            print(f"Journal status update failed, restoring recorded originals: {error}", file=sys.stderr)
