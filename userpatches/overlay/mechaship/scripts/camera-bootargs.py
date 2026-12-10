#!/usr/bin/env python3
"""Apply the tested C920 ALSA quirks without replacing the vendor kernel."""

import re
import sys
from pathlib import Path


CAMERA_ARGS = (
    "snd_usb_audio.vid=0x046d",
    "snd_usb_audio.pid=0x08e5",
    "snd_usb_audio.quirk_flags=8193",
)
CAMERA_KEYS = {arg.split("=", 1)[0] for arg in CAMERA_ARGS}
# Retain literal quoting in unrelated kernel arguments, e.g. foo="a b".
TOKEN = re.compile(r'''(?:[^\s"'\\]+|\\.|"(?:\\.|[^"\\])*"|'[^']*')+''')


def tokens(value: str) -> list[str]:
    result = []
    end = 0
    for match in TOKEN.finditer(value):
        if value[end:match.start()].strip():
            raise ValueError(f"Malformed extraargs: {value!r}")
        result.append(match.group())
        end = match.end()
    if value[end:].strip():
        raise ValueError(f"Malformed extraargs: {value!r}")
    return result


def configure(path: Path) -> None:
    lines = path.read_text().splitlines()
    preserved, args = [], []
    position = None

    for line in lines:
        if line.startswith("extraargs="):
            if position is None:
                position = len(preserved)
            args.extend(tokens(line[len("extraargs="):]))
        else:
            preserved.append(line)

    # Replace prior C920 parameters (including conflicting values), avoiding
    # duplicate options when customization is repeated.
    args = [arg for arg in args if arg.strip("\"'").split("=", 1)[0] not in CAMERA_KEYS]
    extraargs = "extraargs=" + " ".join((*args, *CAMERA_ARGS))
    preserved.insert(len(preserved) if position is None else position, extraargs)
    path.write_text("\n".join(preserved) + "\n")


if __name__ == "__main__":
    configure(Path(sys.argv[1]))
