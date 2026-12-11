#!/usr/bin/env python3
# Adapted from HAMOOPI platforms/ps4. GPL-2.0, see ../docs/packaging.LICENSE.
"""Keep musl from halting during PS4 startup.

OpenOrbis libc compares the auxiliary vector with Linux secure-mode rules.
A mismatch calls poll and then hlt, which the shell reports as CE-34878-0
before main. Skip that path and turn the halts into nops.
"""

import sys
from pathlib import Path

SECURE = bytes.fromhex(
    "483b842480000000751d"
    "488b842488000000"
    "483b842490000000750b"
    "4883bc24d8000000007464"
)
SECURE_PATCHED = bytes.fromhex(
    "483b8424800000009090"
    "488b842488000000"
    "483b8424900000009090"
    "4883bc24d800000000eb64"
)
HALT = bytes.fromhex("85c07902f49b")
HALT_PATCHED = bytes.fromhex("85c07902909b")


def main() -> None:
    path = Path(sys.argv[1])
    data = path.read_bytes()
    if data.count(SECURE) == 1 and data.count(HALT) == 2:
        data = data.replace(SECURE, SECURE_PATCHED, 1)
        data = data.replace(HALT, HALT_PATCHED)
        path.write_bytes(data)
        print("patched musl startup halt")
        return
    if data.count(SECURE_PATCHED) == 1 and data.count(HALT) == 0:
        print("musl startup halt already patched")
        return
    raise SystemExit(
        "musl startup pattern changed: "
        f"secure={data.count(SECURE)} halt={data.count(HALT)}"
    )


if __name__ == "__main__":
    main()
