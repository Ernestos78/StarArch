#!/usr/bin/env python3
"""Enable selected mainline features in the Galaxy S9+ SM-G965F DTS.

Unlike make-dts.py (which derives the S9 SM-G960N tree), this tool preserves
the star2lte model, memory map, battery data and board wiring. It only toggles
the explicit feature markers in the S9+ base DTS and adds the pinctrl noirq
resume properties needed by the BCM4361 PCIe Wi-Fi host.
"""
from __future__ import annotations

import argparse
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

    def replace_exact(old: str, new: str, count: int = 1) -> None:
        nonlocal text
        actual = text.count(old)
        if actual != count:
            raise SystemExit(f"expected {count} occurrence(s) of {old!r}, found {actual}")
        text = text.replace(old, new)

    if not args.power:
        # Same conservative default as make-dts.py: leave the PMIC present,
        # but disable its interrupt consumers until the power stack is selected.
        replace_exact(
            "\t\t\tinterrupt-controller;\n\t\t\t#interrupt-cells = <1>;",
            "\t\t\tinterrupt-controller;\n\t\t\t#interrupt-cells = <1>;\n\t\t\tstatus = \"disabled\";",
        )
        for irq in (0, 2):
            replace_exact(
                f"\t\t\tinterrupt-parent = <&max77705>;\n\t\t\tinterrupts = <{irq}>;",
                f"\t\t\tinterrupt-parent = <&max77705>;\n\t\t\tinterrupts = <{irq}>;\n\t\t\tstatus = \"disabled\";",
            )
    else:
        for marker in (
            'compatible = "maxim,max77705";',
            'compatible = "maxim,max77705-charger";',
            'compatible = "maxim,max77705-battery";',
        ):
            if text.count(marker) != 1:
                raise SystemExit(f"power: expected one {marker!r}, found {text.count(marker)}")

    if not args.touch:
        replace_exact(
            "\t\t\ttouchscreen-size-y = <4096>;",
            "\t\t\ttouchscreen-size-y = <4096>;\n\t\t\tstatus = \"disabled\";",
        )
    else:
        for marker in (
            'compatible = "samsung,s6sy761";',
            "touchscreen-size-x = <4096>;",
            "touchscreen-size-y = <4096>;",
        ):
            if text.count(marker) != 1:
                raise SystemExit(f"touch: expected one {marker!r}, found {text.count(marker)}")

    if args.gpu:
        enable("GPU", 1)
    else:
        replace_exact(
            "\t\t#power-domain-cells = <0>;\n\t\tlabel = \"G3D\";",
            "\t\t#power-domain-cells = <0>;\n\t\tlabel = \"G3D\";\n\t\tstatus = \"disabled\";",
        )
        replace_exact(
            '\t\tclock-output-names = "g3d";',
            '\t\tclock-output-names = "g3d";\n\t\tstatus = "disabled";',
        )

    if args.decon:
        enable("DECON", 1)

    if args.wlan:
        enable("WLAN", 1)

        def add_noirq(node: str) -> None:
            nonlocal text
            token = f"&{node} {{"
            if text.count(token) != 1:
                raise SystemExit(f"{node}: expected one pinctrl node, found {text.count(token)}")
            start_node = text.index(token) + len(token)
            end_node = text.find("\n};", start_node)
            if end_node < 0:
                raise SystemExit(f"{node}: closing brace not found")
            block_node = text[start_node:end_node]
            if "samsung,noirq-resume;" not in block_node:
                # Device-tree syntax requires node properties before child nodes.
                # Insert immediately after the opening brace, not after pin groups.
                insert_at = start_node
                text = text[:insert_at] + "\n\tsamsung,noirq-resume;" + text[insert_at:]

        add_noirq("pinctrl_fsys1")
        add_noirq("pinctrl_peric0")

    inform3_recovery = "\t\t\t\t    <0x1406080c 0x12345674>,\t/* PMU INFORM3 = recovery */"
    if args.fallback == "boot":
        replace_exact(
            inform3_recovery,
            "\t\t\t\t    <0x1406080c 0x12345670>,\t/* PMU INFORM3 = normal boot */",
        )
    elif text.count(inform3_recovery) != 1:
        raise SystemExit("star2lte recovery INFORM3 value is missing or ambiguous")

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
