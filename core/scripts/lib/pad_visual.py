#!/usr/bin/env python3
"""Visual-width-aware padding for terminal output (CJK-safe).

Reads TSV records from stdin where every pair of fields is
(text, target_visible_width). Pads/truncates each text to its target
*visible* width (CJK chars count as 2 columns, ASCII as 1) and writes
the padded fields back as TSV to stdout.

Used by ${BDC_HOME:-$HOME/.bdc}/scripts/session-resume-prompt.sh to align candidate
table columns when topics or projects contain Chinese characters.

Example:
    echo -e "PR 状态自动化\t20\tshared\t13" | pad_visual.py
"""

from __future__ import annotations

import sys
import unicodedata


def visible_width(text: str) -> int:
    return sum(
        2 if unicodedata.east_asian_width(c) in ("W", "F", "A") else 1
        for c in text
    )


def pad(text: str, target: int) -> str:
    width = visible_width(text)
    if width > target:
        # Width of the truncation marker '…' itself depends on locale; we
        # treat ambiguous-width chars as 2 (CJK terminal convention) for
        # consistent alignment in mixed CN/EN tables. Reserve marker_w
        # columns at the end so total visible width equals target exactly.
        marker = "…"
        marker_w = visible_width(marker)
        out: list[str] = []
        cw = 0
        for c in text:
            cc = 2 if unicodedata.east_asian_width(c) in ("W", "F", "A") else 1
            if cw + cc > target - marker_w:
                break
            out.append(c)
            cw += cc
        return "".join(out) + marker + " " * max(0, target - cw - marker_w)
    return text + " " * (target - width)


def main() -> int:
    for raw in sys.stdin:
        parts = raw.rstrip("\n").split("\t")
        padded: list[str] = []
        for i in range(0, len(parts) - 1, 2):
            try:
                width = int(parts[i + 1])
            except (ValueError, IndexError):
                # Pass through invalid pairs verbatim
                padded.append(parts[i])
                continue
            padded.append(pad(parts[i], width))
        sys.stdout.write("\t".join(padded) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
