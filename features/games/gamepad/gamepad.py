#!/usr/bin/env python3
# pyright: reportMissingImports=false, reportUnknownMemberType=false, reportUnknownVariableType=false, reportUnknownArgumentType=false
import errno
import json
import os
import selectors
import signal
import sys
import time
from evdev import AbsInfo, InputDevice, UInput, ecodes

BUTTONS = {
    "a": ecodes.BTN_SOUTH,
    "b": ecodes.BTN_EAST,
    "x": ecodes.BTN_WEST,
    "y": ecodes.BTN_NORTH,
    "lb": ecodes.BTN_TL,
    "rb": ecodes.BTN_TR,
    "start": ecodes.BTN_START,
    "select": ecodes.BTN_SELECT,
    "guide": ecodes.BTN_MODE,
    "l3": ecodes.BTN_THUMBL,
    "r3": ecodes.BTN_THUMBR,
}

TRIGGERS = {
    "lt": ecodes.ABS_Z,
    "rt": ecodes.ABS_RZ,
}

AXIS_PAIRS = {
    "ls_x": (ecodes.ABS_X, "ls_left", "ls_right", -32768, 32767),
    "ls_y": (ecodes.ABS_Y, "ls_up", "ls_down", -32768, 32767),
    "rs_x": (ecodes.ABS_RX, "rs_left", "rs_right", -32768, 32767),
    "rs_y": (ecodes.ABS_RY, "rs_up", "rs_down", -32768, 32767),
    "dpad_x": (ecodes.ABS_HAT0X, "dpad_left", "dpad_right", -1, 1),
    "dpad_y": (ecodes.ABS_HAT0Y, "dpad_up", "dpad_down", -1, 1),
}

CONTROL_TO_AXIS = {
    neg: axis_key
    for axis_key, (_, neg, pos, _, _) in AXIS_PAIRS.items()
} | {
    pos: axis_key
    for axis_key, (_, neg, pos, _, _) in AXIS_PAIRS.items()
}

STICK_ABS = AbsInfo(value=0, min=-32768, max=32767, fuzz=16, flat=128, resolution=0)
TRIGGER_ABS = AbsInfo(value=0, min=0, max=255, fuzz=0, flat=0, resolution=0)
HAT_ABS = AbsInfo(value=0, min=-1, max=1, fuzz=0, flat=0, resolution=0)

CAPABILITIES = {
    ecodes.EV_KEY: list(BUTTONS.values()),
    ecodes.EV_ABS: [
        (ecodes.ABS_X, STICK_ABS),
        (ecodes.ABS_Y, STICK_ABS),
        (ecodes.ABS_Z, TRIGGER_ABS),
        (ecodes.ABS_RX, STICK_ABS),
        (ecodes.ABS_RY, STICK_ABS),
        (ecodes.ABS_RZ, TRIGGER_ABS),
        (ecodes.ABS_HAT0X, HAT_ABS),
        (ecodes.ABS_HAT0Y, HAT_ABS),
    ],
}

def handle_signal(_signum, _frame):
    raise SystemExit(0)


def resolve_key(key_name):
    code = getattr(ecodes, key_name, None)
    if code is None:
        raise ValueError(f"Unknown key name: {key_name}")
    return code


def load_config(path):
    with open(path, "r", encoding="utf-8") as f:
        raw = json.load(f)
    keymap = {resolve_key(k): v for k, v in raw["keymap"].items()}
    toggle_name = raw.get("toggle_key")
    toggle_code = resolve_key(toggle_name) if toggle_name else None
    return keymap, toggle_code


def release_all(ui, pressed):
    if not pressed:
        return
    for control, holders in pressed.items():
        if not holders:
            continue
        if control in BUTTONS:
            ui.write(ecodes.EV_KEY, BUTTONS[control], 0)
        elif control in TRIGGERS:
            ui.write(ecodes.EV_ABS, TRIGGERS[control], 0)
        elif control in CONTROL_TO_AXIS:
            axis_code = AXIS_PAIRS[CONTROL_TO_AXIS[control]][0]
            ui.write(ecodes.EV_ABS, axis_code, 0)
    pressed.clear()
    ui.syn()


def run_devices(device_paths, keymap, toggle_code):
    selector = selectors.DefaultSelector()
    devices = []
    ui = None
    pressed = {}
    gamepad_mode = True
    toggle_armed = False
    try:
        for path in device_paths:
            dev = InputDevice(path)
            devices.append(dev)
            dev.grab()
            selector.register(dev, selectors.EVENT_READ, data=dev)

        ui = UInput(
            CAPABILITIES,
            name="Microsoft X-Box 360 pad",
            vendor=0x045E,
            product=0x028E,
            version=0x0110,
            bustype=ecodes.BUS_USB,
        )

        while True:
            for key, _ in selector.select():
                dev = key.data
                for event in dev.read():
                    if event.type != ecodes.EV_KEY or event.value == 2:
                        continue
                    if toggle_code is not None and event.code == toggle_code:
                        if event.value == 1:
                            toggle_armed = True
                        elif event.value == 0 and toggle_armed:
                            toggle_armed = False
                            gamepad_mode = not gamepad_mode
                            if gamepad_mode:
                                for d in devices:
                                    d.grab()
                                print("Mode: gamepad", flush=True)
                            else:
                                release_all(ui, pressed)
                                for d in devices:
                                    d.ungrab()
                                print("Mode: keyboard", flush=True)
                        continue
                    if event.value == 1:
                        toggle_armed = False
                    if not gamepad_mode:
                        continue

                    control = keymap.get(event.code)
                    if control is None:
                        continue
                    token = (dev.fd, event.code)
                    holders = pressed.setdefault(control, set())
                    if event.value == 1:
                        holders.add(token)
                    else:
                        holders.discard(token)
                    is_down = bool(holders)

                    if control in BUTTONS:
                        ui.write(ecodes.EV_KEY, BUTTONS[control], 1 if is_down else 0)
                    elif control in TRIGGERS:
                        ui.write(ecodes.EV_ABS, TRIGGERS[control], 255 if is_down else 0)
                    elif control in CONTROL_TO_AXIS:
                        axis_code, neg, pos, neg_val, pos_val = AXIS_PAIRS[CONTROL_TO_AXIS[control]]
                        neg_down = bool(pressed.get(neg))
                        pos_down = bool(pressed.get(pos))
                        val = 0
                        if neg_down and not pos_down:
                            val = neg_val
                        elif pos_down and not neg_down:
                            val = pos_val
                        ui.write(ecodes.EV_ABS, axis_code, val)
                    ui.syn()
    finally:
        selector.close()
        if ui is not None:
            ui.close()
        for dev in devices:
            try:
                dev.ungrab()
            except OSError:
                pass
            dev.close()


def main():
    if len(sys.argv) < 3:
        print(f"Usage: {sys.argv[0]} <config_json> <device_path> [device_path...]", file=sys.stderr)
        sys.exit(1)

    signal.signal(signal.SIGTERM, handle_signal)
    signal.signal(signal.SIGINT, handle_signal)

    keymap, toggle_code = load_config(sys.argv[1])
    device_paths = sys.argv[2:]

    while True:
        if not all(os.path.exists(p) for p in device_paths):
            time.sleep(1)
            continue
        try:
            run_devices(device_paths, keymap, toggle_code)
        except OSError as exc:
            print(f"kbd-gamepad device error: {exc}", file=sys.stderr, flush=True)
            if exc.errno in (errno.ENODEV, errno.ENOENT):
                time.sleep(1)
            else:
                sys.exit(1)


if __name__ == "__main__":
    main()
