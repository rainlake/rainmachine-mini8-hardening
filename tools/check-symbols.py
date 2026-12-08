#!/usr/bin/env python3
"""Check that a libssl/libcrypto build exports every symbol the RainMachine's
binaries import (data/openssl-required-symbols.txt).

Usage: check-symbols.py LIBSSL LIBCRYPTO

Compares as sets. Do not use `comm` for this on macOS: it compares in locale
order while these lists are byte-sorted, and it silently drops matches - that
mistake once reported 231 required symbols instead of 615.
"""
import pathlib, subprocess, sys

here = pathlib.Path(__file__).resolve().parent
req = set((here.parent / "data" / "openssl-required-symbols.txt").read_text().split())
out = subprocess.run([sys.executable, "-I", str(here / "dynsyms.py"), "defined", *sys.argv[1:]],
                     capture_output=True, text=True, check=True).stdout
have = set(out.split())
missing = sorted(req - have)
print(f"required {len(req)}, exported {len(have)}, missing {len(missing)}")
if missing:
    print("MISSING:", " ".join(missing))
    sys.exit(1)
print("SYMBOLS_OK")
