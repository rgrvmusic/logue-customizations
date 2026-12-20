NTS-3 panel
===========

See the [NTS-1 panel interface](../../nts1/panel/README.md) for pinout, SPI
settings and framing. See the [NTS-1 mkII panel notes](../../nts1mkii/panel/README.md)
for shared mkII behavior.

Notes are for NTS-3 firmware v1.4.

Shared with NTS-1 mkII
---------------------

- Status and `0x87` dummy framing.
- Host to panel events with 7-bit packed payload.
- Panel to main commands 0 (switch state), 1 (signed delta) and 7 (dummy).
- Command 6 sub-commands 3 and 6.

Differences
-----------

- Command 2 is 5 bytes: `[status][id][msb][lsb][aux]`. `aux` is a flag or
  button state.
- Command 6 adds sub-command 1 with two 14-bit values and a flag, likely
  touchpad X, Y and touch state.
- Parameter changes accept main IDs `0x06` to `0x4e`, plus `0x51` with
  sub-IDs up to `0x0c`. NTS-1 mk1 and mkII IDs do not apply.
- Note on and note off events `0x00` and `0x01` are not handled.
- Unit descriptor `0x11` and edit parameter descriptor `0x12` requests are not
  handled.
- Value requests `0x13` use IDs `0x06` to `0x4e`, plus `0x50` and `0x51`.
- Panel ID allocation, version and bootmode handshake were not found.
  Outgoing events use panel ID 0.
- Verify panel startup and command behavior on hardware.
