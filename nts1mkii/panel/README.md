NTS-1 mkII panel
================

Reference for the panel SPI protocol used by the NTS-1 mkII main board.
See the [NTS-1 panel interface](../../nts1/panel/README.md) for the shared
pinout, electrical connections and SPI settings.

Files in this directory:

- `nts1_panel.h` and `nts1_panel.c`: C panel library with mk1 and mkII
  variants, the mkII button, encoder and pot commands, descriptor requests
  and relaxed panel-ID receive handling.

Transport
---------

- The main board is the SPI master. It supplies SCK in short bursts.
- The panel is an SPI slave in mode 3, LSB first, 8 bit, with a nominal clock
  around 1 MHz.
- The panel drives PANEL_ACK high when it can receive data. Main-to-panel
  traffic stops when PANEL_ACK is low.
- Bytes with bit 7 set are status bytes and start a new message. Bytes with
  bit 7 clear are 7-bit data words.
- A status byte has the form:

```
bit:   7   6   5   4   3   2   1   0
      [1] [E] [P] [P] [P] [C] [C] [C]
```

- Bit 6 is the end-mark bit for panel-to-main status bytes and is ignored when
  receiving.
- Bits 5..3 are the panel address. The panel starts at ID 7. The main board
  allocates ID 0 for the single-panel configuration, and the panel then uses
  `status = 0xC0 | command`.
- Bits 2..0 select the command.
- When the panel has nothing to send, it sends dummy status
  `0xC7 | (panel_id << 3)`. Dummy bytes must not be inserted inside a frame.
- Main-to-panel event payloads are packed LSB first into 7-bit words. Panel to
  main frames use fixed fields and are not packed this way.

Startup and panel allocation
----------------------------

1. The panel starts with panel ID 7 and drives PANEL_ACK high.
2. The main board clocks the bus and sends panel-ID allocation:

```
BE 04 00 <panel_id>
```

3. The panel stores the ID, responds with OTHER version (`0x10`) and OTHER boot
   mode (`0x11`), and begins normal event, parameter and request traffic.
4. The main board may send OTHER status request (`0x01`) or ACK request
   (`0x03`). The panel replies with boot mode or ACK respectively.

Panel to main commands
----------------------

| Command | Frame | Meaning |
|--------:|-------|---------|
| 0 | `[status][id][state]` | Button or key state |
| 1 | `[status][id][delta]` | Relative encoder |
| 2 | `[status][id][msb][lsb]` | Absolute pot value |
| 4 | `[status][event][arg0][arg1]` | Requests and reads |
| 5 | `[status][main_id][sub_id][msb][lsb]` | Parameter change |
| 6 | `[status][length][subcmd]...` | Other control message |

### Command 0: buttons and keys

- `state` bit 0 is the pressed state.
- IDs `0..7` are panel buttons:
  - 0: OSC
  - 1: FILTER
  - 2: AMPEG
  - 3: MOD
  - 4: DELAY
  - 5: REVERB
  - 6: SEQUENCER
  - 7: ARPEGGIATOR
- IDs `8..25` are the keyboard keys.

Pressing a section button selects that section on the panel pages. Holding a
section button while turning the TYPE encoder enters the unit edit-parameter
selection page for that section.

### Command 1: TYPE encoder

- `delta` is a signed 7-bit value from -64 to 63.
- On a section page the encoder changes the selected unit type.
- The unit-type parameter IDs are:

| Section | Unit type main ID |
|---|---:|
| OSC | 0 |
| AMPEG | 6 |
| FILTER | 12 |
| MOD | 18 |
| DELAY | 23 |
| REVERB | 28 |

- While a section button is held, the encoder enters or adjusts the edit
  parameter selection page. Those pages use sub ID `0xFF`:

| Section | Edit parameter main ID |
|---|---:|
| OSC | 5 |
| MOD | 22 |
| DELAY | 27 |
| REVERB | 32 |

### Command 2: A and B pots

- `value = (msb << 7) | lsb`, a 14-bit absolute value.
- Pot ID 1 is the A pot. Pot ID 2 is the B pot. Pot ID 0 is ignored.
- On section pages, A and B adjust the primary parameters of the selected
  section. Holding the section button switches the pot assignment to the
  secondary controls on that section.
- On edit-parameter pages, pot B scales the value using the selected edit
  descriptor minimum and maximum and sets the selected edit parameter. Pot A
  is the normal page parameter.

### Presence gating

The main board reads the panel presence line:

- Main-to-panel events are emitted only while presence is high.
- Commands 1 and 2 are ignored while presence is high.
- To change a unit type or edit parameter, the panel lowers presence, queues
  the command 0, 1 and 2 frames, then raises presence again after the frames
  are sent.
- Commands 0 and 5 are not gated by presence.
- While presence is low, the main board does not emit VALUE or descriptor
  replies. Descriptor requests and value polling should wait until presence is
  high again.

### Command 4: panel requests and reads

Fixed 4-byte frame:

```
[status][event_id][arg0][arg1]
```

| Event | Meaning |
|------:|---------|
| `0x00` | Note off |
| `0x01` | Note on |
| `0x02` | Step tick / clock |
| `0x10` | Unit count request |
| `0x11` | Unit descriptor request |
| `0x12` | Edit parameter descriptor request |
| `0x13` | Value request |

Main-to-panel events use a size byte and a packed payload. Event IDs match the
panel request IDs. The size byte counts the status byte, the size byte itself
and the body.

### Command 5: direct parameter change

Format:

```
[status][main_id][sub_id][msb][lsb]
value = (msb << 7) | lsb
```

For main IDs that accept direct writes, the value is a normalized 14-bit
value:

- `0x0000` maps to the parameter minimum.
- `0x3FFF` maps to the parameter maximum and is treated as `0x4000` before
  scaling.
- Scaling is `min + ((max - min) * value + 0x2000) >> 14`.

Page values are 0..1023, so a UI value must be converted to the 14-bit range
before being sent. For example, a page value of 512 corresponds to 8199, and
8192 reads back as 512.

Only parameter record types 0 to 3 accept direct writes. Unit selector records
(type 6) and edit pseudo-parameter records (type 7) are rejected by command 5.
They must be changed through the command 0, 1 and 2 UI path.

### Command 6: other

ACK, version and boot-mode messages use command 6. Sub-command `0x03` is ACK,
`0x10` is version and `0x11` is boot mode.

Main to panel events
--------------------

| Event | ID | Meaning |
|------:|:---|---------|
| NOTE_OFF | `0x00` | Note off |
| NOTE_ON | `0x01` | Note on |
| STEP_TICK | `0x02` | Clock tick |
| UNIT_DESC | `0x11` | Unit descriptor |
| EDIT_PARAM_DESC | `0x12` | Edit parameter descriptor |
| VALUE | `0x13` | Parameter or unit value |

### Unit type IDs

| Unit | Type ID |
|------|--------:|
| OSC | `0x00` |
| AMPEG | `0x06` |
| FILTER | `0x0C` |
| MOD | `0x12` |
| DELAY | `0x17` |
| REVERB | `0x1C` |

`0x18` and `0x1E` are the mk1 DELAY and REVERB IDs and are not used on mkII.
`0x24` and `0x25` are the ARP pattern and interval IDs.

Unit count request
------------------

Request:

```
C4 10 <type_id> 00
```

Reply is a VALUE event:

```
req_id   = 0x10
main_id  = <type_id>
sub_id   = 0x7F
value    = number of descriptors
```

Descriptor indices run from `0` to `count - 1`. Empty user slots are omitted.

Unit descriptor request
-----------------------

Request:

```
C4 11 <type_id> <index>
```

Reply event `UNIT_DESC`, size `22`:

```
C4 16 11 <19 packed words>
```

Unpacked payload is 16 bytes:

```
[main_id][sub_id][param_count][name]
```

- `main_id` is the requested type ID.
- `sub_id` is the requested unit index.
- `param_count` is the number of parameters reported for the unit.
- `name` is 13 bytes. The main board writes at most 12 characters and a NUL.

### Unit names

Factory units use:

```
"<full name> <short suffix>"
```

The suffix is the beginning of the full name, and the combined string is
clipped to 12 characters. Examples:

| Raw name field | Full display name |
|---|---|
| `PLATE PLA` | `PLATE` |
| `PING PONG PI` | `PING PONG` |
| `HARD CLIP HA` | `HARD CLIP` |
| `HIGHPASS HIG` | `HIGHPASS` |

The panel should strip a trailing space-separated suffix of 1 to 3 characters
when those characters are a prefix of the preceding name. Names without such a
suffix are displayed unchanged.

Edit parameter descriptor request
---------------------------------

Request:

```
C4 12 <arg0> <arg1>
```

`arg0` must be `0x00`. `arg1` is the edit parameter index. The reply is event
`EDIT_PARAM_DESC`, size `24`:

```
C4 18 12 <21 packed words>
```

Unpacked payload is 18 bytes:

```
[main_id][sub_id][value_type][min][max][name]
```

The request path returns descriptors for the selected OSC edit parameters with
`main_id = 0x05` and `sub_id = arg1`. Requests with other `arg0` values do not
return a reply. MOD, DELAY and REVERB edit parameters are addressed through
main IDs 22, 27 and 32 using the panel edit-parameter page path.

Value request
-------------

Request:

```
C4 13 <main_id> <sub_id>
```

Reply is a VALUE event, size `22`:

```
C4 16 13 <19 packed words>
```

Unpacked payload:

```
[req_id=0x13][main_id][sub_id][padding][value_lo][value_hi][padding...]
```

`value_lo` contains bits 0..6 and `value_hi` contains bits 7..14. Unit TYPE
values use the unit index space from the descriptor requests.

Parameter map
-------------

Parameter main IDs and record types:

| Main ID | Meaning | Record type |
|--------:|---------|------------:|
| 0 | OSC TYPE | 6 |
| 1..4 | OSC parameters | 0 |
| 5 | OSC EDIT | 7 |
| 6 | AMPEG TYPE | 2 |
| 7..10 | AMPEG parameters | 0 |
| 12 | FILTER TYPE | 2 |
| 13..16 | FILTER parameters | 0 |
| 18 | MOD TYPE | 6 |
| 19..20 | MOD parameters | 0 |
| 22 | MOD EDIT | 7 |
| 23 | DELAY TYPE | 6 |
| 24..26 | DELAY parameters | 0 |
| 27 | DELAY EDIT | 7 |
| 28 | REVERB TYPE | 6 |
| 29..31 | REVERB parameters | 0 |
| 32 | REVERB EDIT | 7 |
| 33..40 | ARPEGGIATOR and SEQUENCER parameters | 2 / 0 |

- Sub ID `0x0F` addresses unit TYPE selectors and standard parameters.
- Record type 6 parameters are unit selectors and are changed through command
  1 on the section page.
- Record type 7 parameters use sub IDs `0..N-1` for edit parameters and sub ID
  `0xFF` for edit-parameter selection.
- Record type 2 parameters are index selectors with a small range. Scale page
  values to the index range before sending command 5.
- Record type 0 parameters are continuous 0..1023 values mapped to the 14-bit
  normalized range described above.

Status and recovery
-------------------

- A panel that misses a unit descriptor can request it again by index.
- A panel that receives no main-board reply for several seconds should reset
  its descriptor-scan state and retry detection and descriptor requests.
- Panel-ID bits on incoming main-to-panel frames should not be used to reject
  replies. The main board normally emits messages with panel ID 0, including
  after the panel or the main board has restarted.
