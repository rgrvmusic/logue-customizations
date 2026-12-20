//! NTS-1 panel protocol handler. See `README.md`.
//! SPDX-License-Identifier: BSD-3-Clause

#![allow(dead_code)]

// Sizes of the internal, statically allocated byte rings.
pub const TX_CAP: usize = 256;
pub const RX_CAP: usize = 128;

/// RX free space needed for PANEL_ACK high.
pub const RX_MARGIN: usize = 32;

pub const PANEL_ID_DEFAULT: u8 = 7;

const FRAME_CAP: usize = 64;

// Status byte command field (bits 2..0).
pub const CMD_EVENT: u8 = 4;
pub const CMD_PARAM: u8 = 5;
pub const CMD_OTHER: u8 = 6;
pub const CMD_DUMMY: u8 = 7;

// Panel -> main board event IDs (second byte of an event frame).
pub const TX_EV_NOTE_OFF: u8 = 0x00;
pub const TX_EV_NOTE_ON: u8 = 0x01;
pub const TX_EV_REQ_UNIT_COUNT: u8 = 0x10;
pub const TX_EV_REQ_UNIT_DESC: u8 = 0x11;
pub const TX_EV_REQ_EDIT_PARAM_DESC: u8 = 0x12;
pub const TX_EV_REQ_VALUE: u8 = 0x13;

// Main board -> panel event IDs (second byte after the size byte).
pub const RX_EV_NOTE_OFF: u8 = 0x00;
pub const RX_EV_NOTE_ON: u8 = 0x01;
pub const RX_EV_STEP_TICK: u8 = 0x02;
pub const RX_EV_UNIT_DESC: u8 = 0x11;
pub const RX_EV_EDIT_PARAM_DESC: u8 = 0x12;
pub const RX_EV_VALUE: u8 = 0x13;

// Main board -> panel "other" message IDs.
pub const RX_OTHER_SET_PANEL_ID: u8 = 0x00;
pub const RX_OTHER_STATUS_REQ: u8 = 0x01;
pub const RX_OTHER_ACK_REQ: u8 = 0x03;

// Panel -> main board "other" sub-commands.
pub const TX_OTHER_ACK: u8 = 0x03;
pub const TX_OTHER_VERSION: u8 = 0x10;
pub const TX_OTHER_BOOTMODE: u8 = 0x11;

// Parameter main IDs. Values on the wire are 14-bit:
// value = ((msb as u16) << 7) | lsb as u16.
pub const PARAM_OSC_TYPE: u8 = 0;
pub const PARAM_OSC_SHAPE: u8 = 1;
pub const PARAM_OSC_SHIFT_SHAPE: u8 = 2;
pub const PARAM_OSC_LFO_RATE: u8 = 3;
pub const PARAM_OSC_LFO_DEPTH: u8 = 4;
pub const PARAM_OSC_EDIT: u8 = 5;

pub const PARAM_AMPEG_TYPE: u8 = 6;
pub const PARAM_AMPEG_ATTACK: u8 = 7;
pub const PARAM_AMPEG_RELEASE: u8 = 8;
pub const PARAM_AMPEG_LFO_RATE: u8 = 9;
pub const PARAM_AMPEG_LFO_DEPTH: u8 = 10;

pub const PARAM_FILT_TYPE: u8 = 12;
pub const PARAM_FILT_CUTOFF: u8 = 13;
pub const PARAM_FILT_PEAK: u8 = 14;
pub const PARAM_FILT_LFO_RATE: u8 = 15;
pub const PARAM_FILT_LFO_DEPTH: u8 = 16;

pub const PARAM_MOD_TYPE: u8 = 18;
pub const PARAM_MOD_TIME: u8 = 19;
pub const PARAM_MOD_DEPTH: u8 = 20;

pub const PARAM_DEL_TYPE: u8 = 24;
pub const PARAM_DEL_TIME: u8 = 25;
pub const PARAM_DEL_DEPTH: u8 = 26;
pub const PARAM_DEL_MIX: u8 = 28;

pub const PARAM_REV_TYPE: u8 = 30;
pub const PARAM_REV_TIME: u8 = 31;
pub const PARAM_REV_DEPTH: u8 = 32;
pub const PARAM_REV_MIX: u8 = 34;

pub const PARAM_ARP_PATTERN: u8 = 36;
pub const PARAM_ARP_INTERVALS: u8 = 37;
pub const PARAM_ARP_LENGTH: u8 = 38;
pub const PARAM_ARP_STATE: u8 = 39;
pub const PARAM_ARP_TEMPO: u8 = 40;

pub const PARAM_SYS_VERSION: u8 = 41;
pub const PARAM_SYS_GLOBAL: u8 = 42;
pub const PARAM_INVALID: u8 = 0x7F;

pub const PARAM_SUBID_INVALID: u8 = 0x0F;

pub const EDIT_TYPE_PERCENT: u8 = 0;
pub const EDIT_TYPE_PERCENT_BIPOLAR: u8 = 1;
pub const EDIT_TYPE_SELECT: u8 = 2;

#[derive(Clone, Copy, Default)]
pub struct UnitDesc {
    pub main_id: u8,
    pub sub_id: u8,
    pub param_count: u8,
    /// 13 wire bytes; not guaranteed to contain a NUL terminator.
    pub name: [u8; 13],
}

#[derive(Clone, Copy, Default)]
pub struct EditParamDesc {
    pub main_id: u8,
    pub sub_id: u8,
    pub value_type: u8,
    pub min_value: i8,
    pub max_value: i8,
    /// 13 wire bytes; not guaranteed to contain a NUL terminator.
    pub name: [u8; 13],
}

#[derive(Clone, Copy, Default)]
pub struct Value {
    pub req_id: u8,
    pub main_id: u8,
    pub sub_id: u8,
    pub value: u16,
}

/// Application callbacks. Override only the methods you need.
pub trait Handlers {
    fn note_off(&mut self, _note: u8) {}
    fn note_on(&mut self, _note: u8, _velocity: u8) {}
    fn step_tick(&mut self) {}
    fn unit_desc(&mut self, _desc: &UnitDesc) {}
    fn edit_param_desc(&mut self, _desc: &EditParamDesc) {}
    fn value(&mut self, _value: &Value) {}
    fn param_change(&mut self, _param_id: u8, _sub_id: u8, _value: u16) {}
    fn panel_id_assigned(&mut self, _panel_id: u8) {}
}

/// A handler implementation that ignores every event.
pub struct NoHandlers;

impl Handlers for NoHandlers {}

pub struct Panel<H: Handlers> {
    handlers: H,
    panel_id: u8,

    // TX ring: written by the main loop, read by the SPI ISR.
    tx_head: usize,
    tx_tail: usize,
    tx_buf: [u8; TX_CAP],

    // RX ring: written by the SPI ISR, read by the main loop.
    rx_head: usize,
    rx_tail: usize,
    rx_buf: [u8; RX_CAP],

    // Receive parser state.
    rx_cmd: u8,
    frame_len: usize,
    frame: [u8; FRAME_CAP],
    decoded: [u8; FRAME_CAP],
}

impl<H: Handlers> Panel<H> {
    /// Init handler.
    pub fn new(handlers: H) -> Self {
        Self {
            handlers,
            panel_id: PANEL_ID_DEFAULT,
            tx_head: 0,
            tx_tail: 0,
            tx_buf: [0; TX_CAP],
            rx_head: 0,
            rx_tail: 0,
            rx_buf: [0; RX_CAP],
            rx_cmd: 0,
            frame_len: 0,
            frame: [0; FRAME_CAP],
            decoded: [0; FRAME_CAP],
        }
    }

    pub fn panel_id(&self) -> u8 {
        self.panel_id
    }

    pub fn handlers(&self) -> &H {
        &self.handlers
    }

    pub fn handlers_mut(&mut self) -> &mut H {
        &mut self.handlers
    }

    /// SPI RX: one byte from the main board.
    pub fn rx_byte(&mut self, byte: u8) {
        let tail = self.rx_tail;
        let next = ring_advance(tail, RX_CAP);
        if next == self.rx_head {
            return; // RX ring full: caller should have deasserted ACK
        }
        self.rx_buf[tail] = byte;
        self.rx_tail = next;
    }

    /// SPI TX: next byte to send, or dummy.
    pub fn tx_byte(&mut self) -> u8 {
        let head = self.tx_head;
        if head == self.tx_tail {
            return self.panel_status(CMD_DUMMY);
        }
        let byte = self.tx_buf[head];
        self.tx_head = ring_advance(head, TX_CAP);
        byte
    }

    /// Parse RX bytes and call handlers. Call from main loop.
    pub fn poll(&mut self) {
        while self.rx_head != self.rx_tail {
            let head = self.rx_head;
            let byte = self.rx_buf[head];
            self.rx_head = ring_advance(head, RX_CAP);
            self.parser_feed(byte);
        }
    }

    /// True when PANEL_ACK can be high.
    pub fn ack_ready(&self) -> bool {
        let used = ring_used(self.rx_head, self.rx_tail, RX_CAP);
        let free = RX_CAP - 1 - used;
        free > RX_MARGIN
    }

    // --- Messages from the panel to the main board -----------------------

    pub fn note_on(&mut self, note: u8, velocity: u8) -> bool {
        self.tx_push_event(TX_EV_NOTE_ON, note & 0x7F, velocity & 0x7F)
    }

    pub fn note_off(&mut self, note: u8) -> bool {
        self.tx_push_event(TX_EV_NOTE_OFF, note & 0x7F, 0)
    }

    pub fn param_change(&mut self, param_id: u8, sub_id: u8, value: u16) -> bool {
        let frame = [
            self.panel_status(CMD_PARAM),
            param_id & 0x7F,
            sub_id & 0x7F,
            ((value >> 7) & 0x7F) as u8,
            (value & 0x7F) as u8,
        ];
        self.tx_push(&frame)
    }

    pub fn request_unit_count(&mut self, unit_type_id: u8) -> bool {
        self.tx_push_event(TX_EV_REQ_UNIT_COUNT, unit_type_id, 0)
    }

    pub fn request_unit_desc(&mut self, unit_type_id: u8, index: u8) -> bool {
        self.tx_push_event(TX_EV_REQ_UNIT_DESC, unit_type_id, index)
    }

    pub fn request_edit_param_desc(&mut self, index: u8) -> bool {
        self.tx_push_event(TX_EV_REQ_EDIT_PARAM_DESC, PARAM_OSC_TYPE, index)
    }

    pub fn request_value(&mut self, param_id: u8, sub_id: u8) -> bool {
        self.tx_push_event(TX_EV_REQ_VALUE, param_id, sub_id)
    }

    pub fn request_sys_version(&mut self) -> bool {
        self.tx_push_event(TX_EV_REQ_VALUE, PARAM_SYS_VERSION, 0)
    }

    // --- internals -------------------------------------------------------

    fn panel_status(&self, cmd: u8) -> u8 {
        0xC0 | ((self.panel_id & 0x07) << 3) | (cmd & 0x07)
    }

    fn tx_push(&mut self, frame: &[u8]) -> bool {
        let head = self.tx_head;
        let tail = self.tx_tail;
        let used = ring_used(head, tail, TX_CAP);
        let free = TX_CAP - 1 - used;
        if frame.len() > free {
            return false;
        }
        for (i, &byte) in frame.iter().enumerate() {
            self.tx_buf[(tail + i) % TX_CAP] = byte;
        }
        self.tx_tail = (tail + frame.len()) % TX_CAP;
        true
    }

    fn tx_push_event(&mut self, event_id: u8, msb: u8, lsb: u8) -> bool {
        let frame = [
            self.panel_status(CMD_EVENT),
            event_id & 0x7F,
            msb & 0x7F,
            lsb & 0x7F,
        ];
        self.tx_push(&frame)
    }

    fn tx_push_other(&mut self, subcmd: u8, payload: &[u8]) -> bool {
        let total = 3 + payload.len();
        if total > 8 {
            return false;
        }
        let mut frame = [0u8; 8];
        frame[0] = self.panel_status(CMD_OTHER);
        frame[1] = total as u8;
        frame[2] = subcmd;
        frame[3..total].copy_from_slice(payload);
        self.tx_push(&frame[..total])
    }

    fn tx_push_version(&mut self) -> bool {
        self.tx_push_other(TX_OTHER_VERSION, &[0x01, 0x00])
    }

    fn tx_push_bootmode(&mut self) -> bool {
        self.tx_push_other(TX_OTHER_BOOTMODE, &[0x00])
    }

    fn tx_push_ack(&mut self) -> bool {
        self.tx_push_other(TX_OTHER_ACK, &[])
    }

    fn parser_reset(&mut self) {
        self.rx_cmd = 0;
        self.frame_len = 0;
    }

    fn parser_feed(&mut self, byte: u8) {
        if (byte & 0x80) != 0 {
            // Status byte. Bit 6/end-mark is deliberately ignored on receive.
            let clean = byte & !0x40;
            self.parser_reset();
            if clean == 0xBE {
                // Panel-ID allocation is accepted regardless of current ID.
                self.rx_cmd = CMD_OTHER;
            } else if (clean & 0x38) == (self.panel_id << 3) {
                self.rx_cmd = clean & 0x07;
            }
            return;
        }

        if self.rx_cmd == 0 {
            return;
        }
        if self.frame_len >= FRAME_CAP {
            self.parser_reset();
            return;
        }
        self.frame[self.frame_len] = byte;
        self.frame_len += 1;

        match self.rx_cmd {
            CMD_PARAM => {
                if self.frame_len == 4 {
                    let param_id = self.frame[0] & 0x7F;
                    let sub_id = self.frame[1] & 0x7F;
                    let value = ((self.frame[2] as u16 & 0x7F) << 7)
                        | (self.frame[3] as u16 & 0x7F);
                    self.handlers.param_change(param_id, sub_id, value);
                    self.parser_reset();
                }
            }
            CMD_EVENT | CMD_OTHER => {
                if self.frame_len < 1 {
                    return;
                }
                let size = self.frame[0] as usize;
                if size < 3 || size - 1 > FRAME_CAP {
                    self.parser_reset();
                    return;
                }
                if self.frame_len >= size - 1 {
                    if self.rx_cmd == CMD_EVENT {
                        self.handle_rx_event(size as u8);
                    } else {
                        self.handle_rx_other(size as u8);
                    }
                    self.parser_reset();
                }
            }
            _ => self.parser_reset(),
        }
    }

    fn handle_rx_event(&mut self, size: u8) {
        let event_id = self.frame[1] & 0x7F;
        let words = if size >= 3 { (size - 3) as usize } else { 0 };
        let end = 2 + words;
        let bytes = unpack_7to8(&mut self.decoded, &self.frame[2..end]);

        match event_id {
            RX_EV_NOTE_OFF => {
                if bytes >= 2 {
                    let note = self.decoded[0];
                    self.handlers.note_off(note);
                }
            }
            RX_EV_NOTE_ON => {
                if bytes >= 2 {
                    let (note, velocity) = (self.decoded[0], self.decoded[1]);
                    self.handlers.note_on(note, velocity);
                }
            }
            RX_EV_STEP_TICK => self.handlers.step_tick(),
            RX_EV_UNIT_DESC => {
                if bytes >= 16 {
                    let mut desc = UnitDesc {
                        main_id: self.decoded[0],
                        sub_id: self.decoded[1],
                        param_count: self.decoded[2],
                        name: [0; 13],
                    };
                    desc.name.copy_from_slice(&self.decoded[3..16]);
                    self.handlers.unit_desc(&desc);
                }
            }
            RX_EV_EDIT_PARAM_DESC => {
                if bytes >= 18 {
                    let mut desc = EditParamDesc {
                        main_id: self.decoded[0],
                        sub_id: self.decoded[1],
                        value_type: self.decoded[2],
                        min_value: self.decoded[3] as i8,
                        max_value: self.decoded[4] as i8,
                        name: [0; 13],
                    };
                    desc.name.copy_from_slice(&self.decoded[5..18]);
                    self.handlers.edit_param_desc(&desc);
                }
            }
            RX_EV_VALUE => {
                if bytes >= 16 {
                    let value = Value {
                        req_id: self.decoded[0],
                        main_id: self.decoded[1],
                        sub_id: self.decoded[2],
                        value: (self.decoded[4] as u16)
                            | ((self.decoded[5] as u16) << 8),
                    };
                    self.handlers.value(&value);
                }
            }
            _ => {}
        }
    }

    fn handle_rx_other(&mut self, size: u8) {
        let msgid = self.frame[1] & 0x7F;
        match msgid {
            RX_OTHER_SET_PANEL_ID => {
                if size == 4 {
                    let id = self.frame[2] & 0x07;
                    self.panel_id = id;
                    let _ = self.tx_push_version();
                    let _ = self.tx_push_bootmode();
                    self.handlers.panel_id_assigned(id);
                }
            }
            RX_OTHER_STATUS_REQ => {
                let _ = self.tx_push_bootmode();
            }
            RX_OTHER_ACK_REQ => {
                let _ = self.tx_push_ack();
            }
            _ => {}
        }
    }
}

fn ring_advance(index: usize, capacity: usize) -> usize {
    let next = index + 1;
    if next == capacity {
        0
    } else {
        next
    }
}

fn ring_used(head: usize, tail: usize, capacity: usize) -> usize {
    if tail >= head {
        tail - head
    } else {
        capacity - head + tail
    }
}

/// Unpack 7-bit words into bytes, little-endian bit stream, LSB first.
/// Returns the number of complete bytes produced: `floor(words * 7 / 8)`.
fn unpack_7to8(dst: &mut [u8], src: &[u8]) -> usize {
    let words = src.len();
    let bytes = (words * 7) / 8;
    let bytes = bytes.min(dst.len());
    for b in &mut dst[..bytes] {
        *b = 0;
    }
    for (w, &raw) in src.iter().enumerate() {
        let value = raw & 0x7F;
        for bit in 0..7 {
            if ((value >> bit) & 1) == 0 {
                continue;
            }
            let out_bit = w * 7 + bit;
            let byte_index = out_bit / 8;
            if byte_index < bytes {
                dst[byte_index] |= 1u8 << (out_bit % 8);
            }
        }
    }
    bytes
}
