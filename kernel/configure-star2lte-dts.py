#!/usr/bin/env python3
"""Enable selected mainline features in the Galaxy S9+ SM-G965F DTS.

Unlike make-dts.py (which derives the S9 SM-G960N tree), this tool preserves
the star2lte model, memory map, battery data and board wiring. It only toggles
the explicit feature markers in the S9+ base DTS and adds the pinctrl noirq
resume properties needed by the BCM4361 PCIe Wi-Fi host.
"""
from __future__ import annotations

import argparse
import re
from pathlib import Path


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("src", type=Path)
    ap.add_argument("out", type=Path)
    ap.add_argument("--ufs", action="store_true")
    ap.add_argument("--power", action="store_true")
    ap.add_argument("--touch", action="store_true")
    ap.add_argument("--gpu", action="store_true")
    ap.add_argument("--decon", action="store_true")
    ap.add_argument("--wlan", action="store_true")
    ap.add_argument("--fallback", choices=("boot", "recovery"), default="boot")
    args = ap.parse_args()

    text = args.src.read_text(encoding="utf-8")
    original_model = 'model = "Samsung Galaxy S9+ (SM-G965F)";'
    original_compatible = 'compatible = "samsung,star2lte", "samsung,exynos9810";'
    if text.count(original_model) != 1 or text.count(original_compatible) != 1:
        raise SystemExit("star2lte DTS identity is missing or ambiguous; refusing to transform")

    def enable(marker: str, expected: int) -> None:
        nonlocal text
        disabled = f'status = "disabled"; /* {marker}-STATUS */'
        enabled = f'status = "okay"; /* {marker}-STATUS */'
        count = text.count(disabled) + text.count(enabled)
        if count != expected:
            raise SystemExit(f"{marker}: expected {expected} feature markers, found {count}")
        text = text.replace(disabled, enabled)

    if args.ufs:
        enable("UFS", 2)
    if args.gpu:
        enable("GPU", 1)
    if args.decon:
        enable("DECON", 1)
    if args.wlan:
        enable("WLAN", 1)

        def add_noirq(node: str) -> None:
            nonlocal text
            token = f"&{node} {{"
            if text.count(token) != 1:
                raise SystemExit(f"{node}: expected one pinctrl node, found {text.count(token)}")
            start = text.index(token) + len(token)
            end = text.find("\n};", start)
            if end < 0:
                raise SystemExit(f"{node}: closing brace not found")
            block = text[start:end]
            if "samsung,noirq-resume;" not in block:
                text = text[:end] + "\n\tsamsung,noirq-resume;" + text[end:]

        add_noirq("pinctrl_fsys1")
        add_noirq("pinctrl_peric0")

    if args.fallback == "recovery":
        pattern = r"(exynos9810-inform3\s*=\s*<)0x[0-9a-fA-F]+(>;)"
        text, count = re.subn(pattern, r"\g<1>0x12345674\g<2>", text, count=1)
        if count != 1:
            raise SystemExit("star2lte INFORM3 property not found; refusing recovery fallback patch")

    if text.count(original_model) != 1 or text.count(original_compatible) != 1:
        raise SystemExit("star2lte identity changed unexpectedly")
    if args.wlan:
        if text.count('status = "okay"; /* WLAN-STATUS */') != 1:
            raise SystemExit("PCIe WLAN node was not enabled")
        if text.count("samsung,noirq-resume;") < 2:
            raise SystemExit("PCIe pinctrl resume properties were not installed")

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(text, encoding="utf-8")
    print(
        "STAR2LTE_DTS_OK "
        f"ufs={args.ufs} gpu={args.gpu} decon={args.decon} "
        f"wlan={args.wlan} fallback={args.fallback}"
    )


if __name__ == "__main__":
    main()
