NTS-1 main-board panel interface
================================


Pinout and SPI protocol between the Korg Nu:Tekt NTS-1 main board and a custom
panel controller (ESP32, micro:bit/nRF52, RP2040, STM32, AVR, ...).

Based on the Korg Rev.C reference firmware
([nts1_iface.c](https://github.com/korginc/nts-1-customizations/blob/master/Custom_Panel_RevC/Arduino/variants/NTS1_REF_CP_REVC/nts1_iface.c),
[nts1_iface.h](https://github.com/korginc/nts-1-customizations/blob/master/Custom_Panel_RevC/Arduino/variants/NTS1_REF_CP_REVC/nts1_iface.h)).
Korg does not publish a protocol spec.

Implementations are in this directory: C
([`nts1_panel.h`](nts1_panel.h), [`nts1_panel.c`](nts1_panel.c)), Rust
([`nts1_panel.rs`](nts1_panel.rs)) and Zig ([`nts1_panel.zig`](nts1_panel.zig)).


## 1. Roles and wiring

- The **NTS-1 main board is the SPI master** and supplies the clock.
- The **panel controller is the SPI slave**. It has no chip-select input: it is
  always selected and must accept bytes whenever the main board clocks them.
- Logic level is **3.3 V**. The reference panel is not 5 V tolerant.
- The NTS-1 main board supplies 3.3 V on CN1A pin 2. A controller with its own
  3.3 V supply should use a common ground and must not short its supply rail to
  CN1A pin 2.

The NTS-1 main board connections are:

- **CN1A**: power, PANEL_ACK and the pull-up pin. It mates with reference panel
  connector CN2.
- **CN2A**: SPI clock and data, reset and boot. It mates with reference panel
  connector CN7.

Both are 1x7, 2.54 mm pitch connectors. On both NTS-1 connectors, pin 1 and
pin 7 are GND. CN1A pin 2 is +3.3 V. Pin numbers below use the NTS-1 main board
connector names. The reference panel designators are shown in parentheses.
All GND pins are tied together on the reference board.

### CN1A (reference panel CN2) - power, handshake, presence pull-up

| Pin | Net | Direction (panel view) | Function |
|----:|-----|------------------------|----------|
| 1 | GND | - | Ground |
| 2 | +3V3 | main → panel | 3.3 V supply from the main board (1 µF decoupling on the reference) |
| 3 | NC | - | Not connected |
| 4 | NC | - | Not connected |
| 5 | PANEL_ACK | panel → main | Ready handshake, active high, 47 Ω series resistor (R11) on the reference; driven by STM32 PB12 |
| 6 | (pull-up) | - | Pulled up to +3V3 through 10 kΩ (R9). Not connected to the reference MCU |
| 7 | GND | - | Ground |

### CN2A (reference panel CN7) - SPI and main-board control lines

| Pin | Net | Direction (panel view) | Function |
|----:|-----|------------------------|----------|
| 1 | GND | - | Ground |
| 2 | CK_PNL | main → panel | SPI clock (SCK). Reference: PB13/SPI2_SCK, 47 Ω (R12), pull-up enabled |
| 3 | RX_PNL | main → panel | SPI data **to the panel** (host MOSI / panel MOSI input). Reference: PB15, 47 Ω (R14) |
| 4 | TX_PNL | panel → main | SPI data **from the panel** (host MISO / panel MISO output). Reference: PB14, 47 Ω (R13) |
| 5 | ~RESET_PNL | main → panel | Active-low panel reset, routed through the CN11 jumper to the reference MCU's NRST |
| 6 | BOOT_PNL | main → panel | Boot-mode select, divided (1 kΩ/47 kΩ) to the reference MCU's BOOT0 |
| 7 | GND | - | Ground |


Practical notes for a non-reference controller:

- **RX_PNL/TX_PNL are named from the panel's point of view.** RX_PNL is the
  panel's data input (what most MCUs call MOSI in slave mode) and TX_PNL is the
  panel's data output (MISO in slave mode).
- **Connect NTS-1 CN1A pin 6 to 3.3 V through 10 kΩ.** The reference pulls this pin
  up and routes it nowhere else. External ESP32 experiments reported that the
  main board only answered when this pull-up was present. Treat it as required.
- **PANEL_ACK (NTS-1 CN1A pin 5) is a panel output.** It is a flow-control/ready line,
  not chip select. The main board starts or resumes clocking when it is high.
- **RESET_PNL and BOOT_PNL are optional.** They are driven by the main board to
  reset the panel and to enter the STM32 bootloader. A controller that does not
  want the main board to reset it can leave these pins unconnected, as long as
  its SPI pins are high-impedance while it is not ready.
- If your MCU's SPI slave peripheral requires a chip-select input, tie it to its
  asserted level (or configure the peripheral to ignore/avoid CS). There is no
  CS signal on the interface.
- The reference places 47 Ω series resistors on SCK, RX, TX and PANEL_ACK.
  They are good practice, not part of the protocol.
- If wiring only one ground, NTS-1 CN2A pin 1 is known to work in external ESP32
  experiments; connecting all GND pins is safer.


## 2. SPI configuration and PANEL_ACK

The reference STM32 configures SPI2 as:

| Setting | Value |
|---------|-------|
| Role | Slave |
| Data size | 8 bits |
| Bit order | **LSB first** |
| Clock polarity (CPOL) | 1, clock idles high |
| Clock phase (CPHA) | 1, data sampled on the second edge (rising edge), shifted out on the falling edge |
| SPI mode | **Mode 3** |
| Chip select | None (software NSS, permanently selected) |
| Clock rate | ~1 MHz has been measured on the bus. Design the slave for at least a few MHz, since the measured value is not a documented limit |
| Pull-ups | SCK has a pull-up on the reference. Keeping SCK/MISO/MOSI pulled up is reasonable |


### PANEL_ACK flow control

PANEL_ACK is an output from the panel:

- Drive it **high after initialisation** to tell the main board the panel can
  receive bytes.
- The reference lowers it when the receive ring does not have at least ~32
  bytes of free space, and raises it again once the application drains the ring.
- The main board stops/resumes clocking according to this line. If your
  controller cannot deassert it mid-transfer, keep the receive path serviced
  quickly enough; the host sends at most small message frames (the largest
  defined host→panel frame is 24 bytes).

PANEL_ACK is separate from the protocol-level "ACK request" message described
in section 4.3.


## 3. Byte stream and framing

SPI is full-duplex with no transaction boundaries. Each direction is an
independent byte stream:

- A byte with **bit 7 = 1** is a **status byte** and starts a new message.
- A byte with **bit 7 = 0** is a 7-bit data word belonging to the current
  message.
- Any status byte received while assembling a message discards the partial
  message and starts a new one. There are no checksums, sequence numbers or
  retransmissions.
- When the panel has nothing to send, it sends a **dummy status byte**. The
  main board ignores it. Dummy also resets any partial host-side parser state.
- Messages must be sent contiguously. Do not insert a dummy byte in the middle
  of a frame.


### Status byte layout

```
bit:   7   6   5   4   3   2   1   0
      [1] [E] [P] [P] [P] [C] [C] [C]
```

| Field | Bits | Meaning |
|-------|------|---------|
| Start | 7 | Always 1. Marks a status byte. |
| E (end-mark) | 6 | Set to 1 on every status byte sent by the reference panel and ignored on receive. |
| P (panel ID) | 5..3 | 3-bit panel address (0..7). The panel boots with ID 7. |
| C (command) | 2..0 | 4 = event, 5 = parameter, 6 = other/control, 7 = dummy |

Command values:

| C | Name | Purpose |
|---|------|---------|
| 4 | EVENT | Notes, ticks, requests and request responses |
| 5 | PARAM | Parameter (knob/button) value change |
| 6 | OTHER | Control/status messages and panel-ID allocation |
| 7 | DUMMY | No message; idle filler |

For panel → main messages this document writes the status as
`S4`, `S5`, `S6`, `S7`:

```
S4 = 0xC4 | ((panel_id & 7) << 3)   (event)
S5 = 0xC5 | ((panel_id & 7) << 3)   (param)
S6 = 0xC6 | ((panel_id & 7) << 3)   (other)
S7 = 0xC7 | ((panel_id & 7) << 3)   (dummy)
```

All examples below assume the panel has been assigned **ID 0**, so
`S4=0xC4`, `S5=0xC5`, `S6=0xC6`, `S7=0xC7`.

> **Reference quirk:** the reference TX code intends to form
> `(panel_id & 0x38) | command`, but due to operator precedence and a missing
> OR of `panel_id` it actually emits `0xC4`/`0xC5`/`0xC6` (P=000) regardless
> of the assigned ID. It works with ID 0, where the correct encoding is also
> `0xC4`/`0xC5`/`0xC6`. The portable implementations put the
> assigned panel ID in bits 5..3 as the format implies. On a single-panel
> system hosted with ID 0 the bytes are identical.


## 4. Main board → panel messages

The main board addresses messages to the panel ID in bits 5..3. The panel
starts with ID **7** (`P=111`), so before allocation it accepts messages with
`P=111`. Panel-ID allocation (section 4.3) is always accepted, regardless of the
current ID. Bit 6 of received status bytes is ignored, so both `0x84...` and
`0xC4...` forms are accepted for the same command.

All data bytes have bit 7 = 0.


### 4.1 Event (`C=4`)

```
[status C=4] [size] [event_id] [word0] [word1] ... [word(n-1)]
```

- `size` is the **total frame length in bytes**, including the status byte,
  the `size` byte itself and the event ID. `size = 3 + n`.
- `event_id` is 7 bits.
- The payload is `n = size - 3` **7-bit words**, unpacked to 8-bit bytes as
  described in section 7. For an empty payload (`step_tick`), `size = 3` and
  there are no payload words.

| Event ID | Name | Payload (after unpacking) | Words | Frame `size` |
|---------:|------|---------------------------|------:|-------------:|
| 0x00 | NOTE_OFF | 2 bytes: `note, padding` | 3 | 6 |
| 0x01 | NOTE_ON | 2 bytes: `note, velocity` | 3 | 6 |
| 0x02 | STEP_TICK | none | 0 | 3 |
| 0x11 | UNIT_DESC | 16 bytes (see below) | 19 | 22 |
| 0x12 | EDIT_PARAM_DESC | 18 bytes (see below) | 21 | 24 |
| 0x13 | VALUE | 16 bytes (see below) | 19 | 22 |

Payload layouts (little-endian fields, as in the reference C structs):

- **UNIT_DESC** (`nts1_rx_unit_desc_t`):
  `main_id (1)`, `sub_id (1)`, `param_count (1)`, `name[13]`.
  The name is 13 bytes and may not be NUL-terminated.
- **EDIT_PARAM_DESC** (`nts1_rx_edit_param_desc_t`):
  `main_id (1)`, `sub_id (1)`, `value_type (1)`, `min (int8)`, `max (int8)`,
  `name[13]`. `value_type`: 0 = percent, 1 = percent bipolar, 2 = select.
- **VALUE** (`nts1_rx_value_t`):
  `req_id (1)`, `main_id (1)`, `sub_id (1)`, `padding (1)`,
  `value (uint16, little-endian)`, `padding2[10]`.
  Padding bytes are zero in the reference.

Example, `NOTE_ON` note 60 (0x3C), velocity 100 (0x64), sent to panel ID 0:

```
event_id = 0x01
payload bytes = 3C 64
7-bit words   = 3C 48 01        (see section 7)
size          = 6                (status + size + event + 3 words)
frame         = 84 06 01 3C 48 01
```

With the end-mark bit set the status byte is `C4` instead of `84`; the panel
accepts both.


### 4.2 Parameter change (`C=5`)

```
[status C=5] [param_id] [param_sub_id] [msb] [lsb]
```

Fixed 5 bytes. There is no size byte and no 7-to-8 packing.

- `param_id` and `param_sub_id` are the main/sub parameter IDs (section 8).
- `value = (msb << 7) | lsb`, a 14-bit value. Continuous parameters normally
  use 0..1023; selector/type parameters use a 0-based index.
- Use sub-ID `0x0F` when a parameter has no sub-ID.

Example: OSC SHAPE (main ID 1) = 512 (msb = 4, lsb = 0), to ID 0:

```
85 01 0F 04 00
```


### 4.3 Other / control (`C=6`)

```
[status C=6] [size] [msgid] [payload...]
```

`size` is the total frame length in bytes including the status byte
(`size = 3 + payload_len`).

| `msgid` | Name | `size` | Payload | Action |
|--------:|------|-------:|---------|--------|
| 0x00 | SET_PANEL_ID | 4 | `panel_id` (low 3 bits) | Set the panel's 3-bit ID. The reference requires the allocation status to be `0xBE` (or `0xFE` with bit 6 set): `P=111, C=6`. It then sends VERSION and BOOTMODE responses. |
| 0x01 | STATUS_REQ | 3 | none | Panel replies with BOOTMODE. |
| 0x03 | ACK_REQ | 3 | none | Panel replies with ACK. |

Examples:

```
Set panel ID 0:         BE 04 00 00
Status request, ID 0:   86 03 01
ACK request, ID 0:      86 03 03
```

`0xBE | 0x40 = 0xFE` is also accepted for allocation because bit 6 is stripped.
SET_PANEL_ID is accepted before and after an ID has been assigned.


### 4.4 Dummy (`C=7`)

`S7` (`0x87 | (panel_id << 3)` with no payload). Ignored by the reference
parser; it only resets any in-progress message.


## 5. Panel → main board messages

These are the messages the custom-panel firmware sends. They are the same
status-byte format, but the event layout is **not** identical to the
main→panel event layout: panel→main events are a fixed 4 bytes with no size
byte and no bit packing.


### 5.1 Event (`C=4`)

```
[status C=4] [event_id] [msb] [lsb]
```

Always 4 bytes. `event_id`, `msb` and `lsb` are 7-bit values (bit 7 = 0).

| Event ID | Name | `msb` | `lsb` |
|---------:|------|-------|-------|
| 0x00 | NOTE_OFF | note (0..127) | 0 |
| 0x01 | NOTE_ON | note (0..127) | velocity (0..127) |
| 0x10 | REQ_UNIT_COUNT | unit type parameter ID (section 8) | 0 |
| 0x11 | REQ_UNIT_DESC | unit type parameter ID | unit index |
| 0x12 | REQ_EDIT_PARAM_DESC | `NTS1_PARAM_OSC_TYPE` (0) | edit parameter index |
| 0x13 | REQ_VALUE | main parameter ID | sub parameter ID |

Examples (panel ID 0):

```
Note on, note 60, velocity 100:     C4 01 3C 64
Note off, note 60:                  C4 00 3C 00
Request OSC unit count:             C4 10 00 00
Request unit descriptor (type 30, index 2): C4 11 1E 02
Request OSC edit param descriptor 1: C4 12 00 01
Request system version:             C4 13 29 00    (0x29 = 41 = NTS1_PARAM_SYS_VERSION)
Request value of OSC SHAPE:         C4 13 01 0F
```

Requests (`0x10`..`0x13`) cause the main board to reply with main→panel
events: `VALUE` for counts and parameter values, `UNIT_DESC` for unit
descriptions, and `EDIT_PARAM_DESC` for edit-parameter descriptions. The
`VALUE.req_id` field identifies the request context.


### 5.2 Parameter change (`C=5`)

```
[status C=5] [param_id] [param_sub_id] [msb] [lsb]
```

Fixed 5 bytes, same encoding as the main→panel parameter change:
`value = (msb << 7) | lsb`. Use sub-ID `0x0F` when there is no sub-ID.

Example: OSC SHAPE (main ID 1) = 512, sub-ID 0x0F:

```
C5 01 0F 04 00
```


### 5.3 Other / control (`C=6`)

```
[status C=6] [size] [subcmd] [payload...]
```

`size` is the total frame length including the status byte.

| `subcmd` | Name | `size` | Payload | When to send |
|---------:|------|-------:|---------|--------------|
| 0x03 | ACK | 3 | none | Reply to main→panel ACK_REQ |
| 0x10 | VERSION | 5 | `01 00` | Sent after panel-ID allocation |
| 0x11 | BOOTMODE | 4 | `00` | Sent after allocation and in reply to STATUS_REQ |

Exact bytes for panel ID 0:

```
Version:   C6 05 10 01 00
Bootmode:  C6 04 11 00
ACK:       C6 03 03
```


### 5.4 Dummy (`C=7`)

```
S7 = 0xC7 | ((panel_id & 7) << 3)
```

Sent whenever the panel has no queued bytes. With the initial ID 7, dummy is
`0xFF`; after allocation to ID 0 it is `0xC7`.


## 6. Startup sequence

1. The panel configures its SPI slave (mode 3, LSB first, 8-bit, no CS) and the
   PANEL_ACK output. It starts with panel ID 7.
2. The panel drives PANEL_ACK high and makes sure its transmit path will return
   dummy bytes while it has nothing to send (the reference preloads four dummy
   bytes into the SPI TX FIFO).
3. The main board begins clocking and sends a panel-ID allocation, normally
   `BE 04 00 <id>` (ID 0 is the common single-panel case).
4. The panel stores the new ID and queues `VERSION` followed by `BOOTMODE`.
5. The main board may later send `STATUS_REQ` / `ACK_REQ`; the panel replies
   with `BOOTMODE` / `ACK`. Normal event, parameter and request traffic follows.

The panel must tolerate any bytes before the allocation (for example the main
board's own probes or dummies): ignore data outside a valid message, and
resynchronise on every status byte.


## 7. 7-bit packing (main board → panel event payloads only)

Only main→panel event payloads use this packing. Panel→main events use fixed
7-bit fields; parameter changes use fixed `msb`/`lsb` fields.

The payload bytes are treated as one little-endian bit stream (byte 0 bit 0
first, then byte 0 bit 1, ...), split into 7-bit words, each stored in bits 6..0
of a wire byte with bit 7 = 0. Unused high bits in the final word are zero.

Unpacking:

```
for w in 0..nwords-1:
    for bit in 0..6:
        out_bit = w*7 + bit
        if (word[w] >> bit) & 1:
            dest[out_bit / 8] |= 1 << (out_bit % 8)
```

The number of complete output bytes is `floor(nwords * 7 / 8)`; for the defined
event payloads:

| Payload bytes | 7-bit words | Frame `size` |
|--------------:|------------:|-------------:|
| 0 (`STEP_TICK`) | 0 | 3 |
| 2 (`NOTE_ON/OFF`) | 3 | 6 |
| 16 (`UNIT_DESC`, `VALUE`) | 19 | 22 |
| 18 (`EDIT_PARAM_DESC`) | 21 | 24 |

Example for `NOTE_ON` note 60 (0x3C), velocity 100 (0x64):

```
bytes:  3C = 0011 1100   64 = 0110 0100
bits (LSB first): 00111100 00100110
7-bit words:
  w0 = bits 0..6   = 0x3C
  w1 = bits 7..13  = 0x48
  w2 = bits 14..15 = 0x01
wire: C4 06 01 3C 48 01    (status, size=6, event=1, w0, w1, w2)
```

The reference helper `nts1_size_7to8()` has off-by-one edge cases for exact
multiples of 8 words and underflows for zero words. `STEP_TICK` is dispatched
without using the decoded size, so it works in practice. The portable C code
uses the general bit-stream form above and handles zero words explicitly.


## 8. Parameter and event ID reference

### Parameter main IDs

| Range | Unit | IDs |
|------:|------|-----|
| 0..5 | Oscillator | 0 TYPE, 1 SHAPE, 2 SHIFT_SHAPE, 3 LFO_RATE, 4 LFO_DEPTH, 5 EDIT (sub-IDs 0..5) |
| 6..11 | Amp EG | 6 TYPE, 7 ATTACK, 8 RELEASE, 9 LFO_RATE, 10 LFO_DEPTH, 11 unused |
| 12..17 | Filter | 12 TYPE, 13 CUTOFF, 14 PEAK, 15 LFO_RATE, 16 LFO_DEPTH, 17 unused |
| 18..23 | Modulation FX | 18 TYPE, 19 TIME, 20 DEPTH, 21..23 unused |
| 24..29 | Delay FX | 24 TYPE, 25 TIME, 26 DEPTH, 27 unused, 28 MIX, 29 unused |
| 30..35 | Reverb FX | 30 TYPE, 31 TIME, 32 DEPTH, 33 unused, 34 MIX, 35 unused |
| 36..40 | Arpeggiator | 36 PATTERN, 37 INTERVALS, 38 LENGTH, 39 STATE, 40 TEMPO |
| 41..42 | System | 41 VERSION (read-only), 42 GLOBAL (sub-IDs 0..9) |
| 0x7F | Invalid | `NTS1_PARAM_INVALID` |

Sub-IDs:

- OSC EDIT: 0..5 (`osc_edit1` .. `osc_edit6`)
- Invalid / no sub-ID: `0x0F`
- SYS GLOBAL: 0 INPUT_ROUTE, 1 INPUT_TRIM, 2 SYNCOUT_POLARITY,
  3 SYNCIN_POLARITY, 4 TEMPO_RANGE, 5 CLOCK_SOURCE, 6 SHORT_MESSAGE,
  7 MIDI_ROUTE, 8 MIDI_CHANNEL, 9 SYNC_STEP

Unit type IDs used by `REQ_UNIT_COUNT` / `REQ_UNIT_DESC` are the `TYPE`
parameter IDs: OSC 0, AMPEG 6, FILT 12, MOD 18, DEL 24, REV 30,
ARP_PATTERN 36, ARP_INTERVALS 37.

Value encoding on the wire:

```
value = (msb << 7) | lsb        (14 bits, msb/lsb each 0..127)
```

Most continuous controls use 0..1023. Type/selector values use a 0-based index.
The number of units and the valid range for edit parameters can be discovered
at runtime with `REQ_UNIT_COUNT`, `REQ_UNIT_DESC` and `REQ_EDIT_PARAM_DESC`.


## 9. Portable interfaces (C, Rust, Zig)

This directory contains three equivalent implementations of the protocol as a
hardware-independent byte pump. They use fixed-size rings and no dynamic allocation:

| File | Language | Notes |
|------|----------|-------|
| [`nts1_panel.h`](nts1_panel.h), [`nts1_panel.c`](nts1_panel.c) | C99 | No libc beyond `memset`/`memcpy`; builds for ESP32, nRF52 (micro:bit V2), RP2040, STM32 and AVR |
| [`nts1_panel.rs`](nts1_panel.rs) | Rust | `core` only (`no_std`-compatible); event callbacks via the `Handlers` trait |
| [`nts1_panel.zig`](nts1_panel.zig) | Zig | No imports; event callbacks via the `Handlers` function-pointer struct |

The model is deliberately small and identical in all three:

| Operation | C | Rust | Zig |
|-----------|---|------|-----|
| Receive one byte | `nts1_panel_rx_byte(p, b)` | `panel.rx_byte(b)` | `panel.rxByte(b)` |
| Transmit one byte | `nts1_panel_tx_byte(p)` | `panel.tx_byte()` | `panel.txByte()` |
| Parse and dispatch | `nts1_panel_poll(p)` | `panel.poll()` | `panel.poll()` |
| PANEL_ACK level | `nts1_panel_ack_ready(p)` | `panel.ack_ready()` | `panel.ackReady()` |
| Note on / note off | `nts1_panel_note_on/off` | `panel.note_on/off` | `panel.noteOn/off` |
| Parameter change | `nts1_panel_param_change` | `panel.param_change` | `panel.paramChange` |
| Requests | `nts1_panel_request_*` | `panel.request_*` | `panel.request*` |
| Construct | `nts1_panel_init` | `Panel::new(handlers)` | `Panel.init(handlers)` |

`rx_byte`/`rxByte` is called from the SPI receive path (one call per byte from
the main board). `tx_byte`/`txByte` is called from the SPI transmit path and
returns the next queued byte, or the correct dummy status byte when the queue
is empty. `poll` drains the RX ring and invokes handlers from the main loop.
`ack_ready`/`ackReady` tells you whether PANEL_ACK may be driven high.

The receive path uses an RX ring filled by the ISR and drained by `poll()`. The
transmit path uses a TX ring: a complete frame is published atomically, and the
ISR pops one byte per byte clocked by the main board. The panel-ID allocation
and the version/bootmode/ACK replies are handled inside the library; your
handlers only see application events.


### C

```c
#include "nts1_panel.h"

static nts1_panel_t panel;

static const nts1_panel_handlers_t handlers = {
  .note_off = on_note_off,
  .note_on = on_note_on,
  .step_tick = on_step_tick,
  /* unit_desc, edit_param_desc, value, param_change, panel_id_assigned optional */
};

/* SPI byte interrupt: one byte clocked in, one byte expected out. */
void spi_slave_isr(void) {
  uint8_t rx = spi_read_rx_byte();
  nts1_panel_rx_byte(&panel, rx);
  spi_write_tx_byte(nts1_panel_tx_byte(&panel));
  set_panel_ack(nts1_panel_ack_ready(&panel));
}

void main_loop(void) {
  nts1_panel_poll(&panel);                 /* dispatch received events */
  set_panel_ack(nts1_panel_ack_ready(&panel));
  nts1_panel_note_on(&panel, 60, 100);     /* when a key is pressed: C4 01 3C 64 for ID 0 */
}
```

`nts1_panel_init(&panel, &handlers, user)` sets the initial panel ID to 7 and
clears both rings. Set other handler fields in `handlers` as needed.

### Rust

```rust
use nts1_panel::{Handlers, Panel};

#[derive(Default)]
struct App { /* your state */ }

impl Handlers for App {
  fn note_on(&mut self, note: u8, velocity: u8) { /* update UI, LEDs, ... */ }
}

let mut panel = Panel::new(App::default());
// SPI ISR:   panel.rx_byte(rx); spi_write(panel.tx_byte());
// main loop: panel.poll(); set_ack(panel.ack_ready());
```

Override only the `Handlers` methods you need; the other callbacks default to
no-ops. `UnitDesc.name` and `EditParamDesc.name` are fixed `[u8; 13]` arrays
(the wire fields are not NUL-terminated). `panel.handlers()` / `handlers_mut()`
give access to your state between polls.


### Zig

```zig
const nts1_panel = @import("nts1_panel.zig");

var app: App = .{};
var panel = nts1_panel.Panel.init(.{
  .user = &app,
  .note_on = App.onNoteOn,
});
// SPI ISR:   panel.rxByte(rx); spi_write(panel.txByte());
// main loop: panel.poll(); set_ack(panel.ackReady());
```

Leave callback fields null to ignore events. `UnitDesc.name` and
`EditParamDesc.name` are `[13]u8` arrays (not NUL-terminated).

The libraries do not drive any GPIOs or SPI peripheral; that is the only
hardware-specific code you need to write.


### Porting notes

- **No chip select:** configure the SPI slave as always selected, or tie its CS
  input to the asserted level. ESP32 SPI-slave drivers, for example, expect a
  CS pin and the reference experiments held it permanently asserted.
- **Bit order:** make sure the hardware shifts LSB first. If your SPI
  peripheral only supports MSB-first, reverse the bits of every byte in the
  TX/RX byte pump.
- **TX timing:** the slave's next TX byte must be available before/while the
  master clocks the current byte. `tx_byte`/`txByte` can be called from the SPI
  TX-empty/RX-not-empty interrupt, or used to fill a DMA buffer.
- **RX backpressure:** call `poll` frequently while PANEL_ACK is high. If you
  cannot deassert PANEL_ACK, keep the ring drained; otherwise the RX ring drops
  data once full.
- **Shared state:** the C struct can live in ordinary static memory. In Rust and
  Zig, place `Panel` in a shared static/critical-section cell (or equivalent)
  because RX/TX byte methods are called from the SPI ISR while the main loop
  calls `poll` and the send methods. Keep one producer per ring, as in the C
  design.


## 10. Getting started checklist

1. Wire GND (CN2A pin 1 and others), 3.3 V logic, SCK (CN2A pin 2), MOSI to
   panel RX (CN2A pin 3), panel TX to host MISO (CN2A pin 4), and PANEL_ACK
   (CN1A pin 5, panel output).
2. Add a 10 kΩ pull-up from CN1A pin 6 to 3.3 V.
3. Configure the controller as SPI slave, mode 3, LSB first, 8-bit, no CS.
4. Drive PANEL_ACK high when ready; return dummy bytes when idle.
5. Wait for `BE 04 00 <id>`; store the ID and send `C6 05 10 01 00` and
   `C6 04 11 00`.
6. Send a test note with `C4 01 <note> <velocity>` (for ID 0). If the note
   plays, the SPI direction and framing are correct.
7. Use a logic analyser if anything is unclear: SCK, RX_PNL, TX_PNL and
   PANEL_ACK together show the whole exchange.


## References

- [nts1_iface.c](https://github.com/korginc/nts-1-customizations/blob/master/Custom_Panel_RevC/Arduino/variants/NTS1_REF_CP_REVC/nts1_iface.c)
  and [nts1_iface.h](https://github.com/korginc/nts-1-customizations/blob/master/Custom_Panel_RevC/Arduino/variants/NTS1_REF_CP_REVC/nts1_iface.h):
  reference implementation.
- [KiCAD netlist](https://github.com/korginc/nts-1-customizations/blob/master/Custom_Panel_RevC/KiCAD/NTS-1_CustomPanel.net)
  and [schematic](https://github.com/korginc/nts-1-customizations/blob/master/Custom_Panel_RevC/schematic.pdf):
  pinout and pull-ups.
- [NTS-1 Arduino library](https://github.com/korginc/nts-1-customizations/tree/master/Custom_Panel_RevC/Arduino/libraries/NTS-1):
  C++ wrapper and examples.
- [Korg NTS-1 Customizations](https://korginc.github.io/nts-1-customizations/):
  assembly and programming notes.
- [eudes/korg-nts1-esp32](https://github.com/eudes/korg-nts1-esp32):
  ESP32 notes. Source for the ~1 MHz clock, CN1A pin 6 pull-up and always-selected SPI slave details.
