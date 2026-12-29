#!/usr/bin/env python3
"""Patch btbcm.c and hci_bcm.c for the StarArch star2lte BCM4361.

The BCM4361B2 firmware answers LE Read Transmit Power (0x204b) with one byte;
the host then fails setup with -38 ("unexpected cc 0x204b length: 1 < 3").
Mainline btbcm knows such controllers only through DMI, which a phone does not
have, so StarArch sets the quirk from the device-tree compatible.

hci_bcm attached through btattach has no operational speed and stays at
115200 baud; this board runs its UART at 3 Mbaud (Samsung's own setting).
Both edits are asserted: a changed upstream file fails the build instead of
silently dropping the quirk.
"""
import sys
from pathlib import Path

COMPAT = 'of_machine_is_compatible("samsung,star2lte") ||\n\t    of_machine_is_compatible("samsung,starlte")'

def ensure_of_include(src: str) -> str:
    if "#include <linux/of.h>" not in src:
        src = src.replace('#include <linux/module.h>\n',
                          '#include <linux/module.h>\n#include <linux/of.h>\n', 1)
    return src

def main() -> None:
    tree = Path(sys.argv[1])

    path = tree / "drivers/bluetooth/btbcm.c"
    src = path.read_text()
    old = "\tif (dmi_first_match(disable_broken_read_transmit_power))\n"
    new = f"\tif (dmi_first_match(disable_broken_read_transmit_power) ||\n\t    {COMPAT})\n"
    if new not in src:
        assert src.count(old) == 1, "btbcm.c changed: look at the quirk again"
        src = src.replace(old, new)
        src = ensure_of_include(src)
        path.write_text(src)

    path = tree / "drivers/bluetooth/hci_bcm.c"
    src = path.read_text()
    old = ("\telse if (hu->proto->oper_speed)\n"
           "\t\tspeed = hu->proto->oper_speed;\n"
           "\telse\n"
           "\t\tspeed = 0;\n\n"
           "\tif (speed) {\n"
           "\t\terr = bcm_set_baudrate(hu, speed);\n")
    new = ("\telse if (hu->proto->oper_speed)\n"
           "\t\tspeed = hu->proto->oper_speed;\n"
           f"\telse if ({COMPAT})\n"
           "\t\tspeed = 3000000;\t/* btattach: Samsung's UART speed */\n"
           "\telse\n"
           "\t\tspeed = 0;\n\n"
           "\tif (speed) {\n"
           "\t\terr = bcm_set_baudrate(hu, speed);\n")
    if new not in src:
        assert src.count(old) == 1, "hci_bcm.c changed: look at the speed again"
        src = src.replace(old, new)
        src = ensure_of_include(src)
        path.write_text(src)

    print("PATCH_BTBCM_OK")

if __name__ == "__main__":
    main()
