NTS-1 mkII panel
================

See the [NTS-1 panel interface](../../nts1/panel/README.md) for pinout, SPI
settings, framing, message formats and the C, Rust and Zig helpers.

Notes below are for NTS-1 mkII firmware v1.3.

Shared with NTS-1 mk1
---------------------

- Event frame: `[status][event_id][msb][lsb]`.
- Note on `0x01` and note off `0x00`.
- Requests `0x10` to `0x13`.
- Replies: unit descriptor `0x11` (16 bytes), edit parameter descriptor `0x12`
  (18 bytes), value `0x13` (16 bytes).
- Host to panel events: status `0x84`, size, event ID and 7-bit packed payload.
- Parameter change: `[status][main_id][sub_id][msb][lsb]`.
- Main IDs 0, 6, 12 and 18 for OSC, AMPEG, FILT and MOD.
- System IDs: version `0x29`, global `0x2a`.

Differences from NTS-1 mk1
--------------------------

Added panel to main commands
----------------------------

| Cmd | Bytes | Frame | Use |
|----:|------:|-------|-----|
| 0 | 3 | `[status][id][state]` | Switch or key state. Only bit 0 of `state` is used. |
| 1 | 3 | `[status][id][delta]` | Relative control, such as an encoder. `delta` is signed 7-bit (-64 to 63). |
| 2 | 4 | `[status][id][msb][lsb]` | Absolute 14-bit control value: `(msb << 7) \| lsb`. |

Command 0 sets or clears a bit in a button mask. Command 1 adds the signed delta
to the current value and clamps it. Command 2 stores a clamped or scaled value.
The firmware uses IDs up to `0x19` for command 0 and up to 3 for commands 1 and
2. Each ID is interpreted by the current firmware mode (values 2 to 5). NTS-1
mk1 has no equivalent commands.

- Unit type IDs differ after MOD. Descriptor requests accept `0x00`, `0x06`,
  `0x0c`, `0x12`, `0x17`, `0x1c`, `0x24` and `0x25`. Do not use mk1 delay and
  reverb type IDs `0x18` and `0x1e`.
- Parameter definitions and ranges differ. Global sub-IDs go up to `0x0e`.
- Command 6 handles only sub-commands 3 and 6.
- Panel ID allocation `0xBE`, version `0x10` and bootmode `0x11` were not
  found. Outgoing events use status `0x84`, so panel ID 0.
- Verify panel startup and command 6 behavior on hardware.

