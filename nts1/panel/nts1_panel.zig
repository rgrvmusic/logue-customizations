//! NTS-1 panel protocol handler. See `README.md`.
//! SPDX-License-Identifier: BSD-3-Clause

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
// value = (@as(u16, msb) << 7) | @as(u16, lsb).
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

pub const UnitDesc = struct {
    main_id: u8,
    sub_id: u8,
    param_count: u8,
    /// 13 wire bytes; not guaranteed to contain a NUL terminator.
    name: [13]u8,
};

pub const EditParamDesc = struct {
    main_id: u8,
    sub_id: u8,
    value_type: u8,
    min_value: i8,
    max_value: i8,
    /// 13 wire bytes; not guaranteed to contain a NUL terminator.
    name: [13]u8,
};

pub const Value = struct {
    req_id: u8,
    main_id: u8,
    sub_id: u8,
    value: u16,
};

/// Application callbacks. Leave a field null to ignore that event.
pub const Handlers = struct {
    user: ?*anyopaque = null,
    note_off: ?*const fn (user: ?*anyopaque, note: u8) void = null,
    note_on: ?*const fn (user: ?*anyopaque, note: u8, velocity: u8) void = null,
    step_tick: ?*const fn (user: ?*anyopaque) void = null,
    unit_desc: ?*const fn (user: ?*anyopaque, desc: *const UnitDesc) void = null,
    edit_param_desc: ?*const fn (user: ?*anyopaque, desc: *const EditParamDesc) void = null,
    value: ?*const fn (user: ?*anyopaque, value: *const Value) void = null,
    param_change: ?*const fn (user: ?*anyopaque, param_id: u8, sub_id: u8, value: u16) void = null,
    panel_id_assigned: ?*const fn (user: ?*anyopaque, panel_id: u8) void = null,
};

pub const Panel = struct {
    handlers: Handlers,
    panel_id: u8,

    // TX ring: written by the main loop, read by the SPI ISR.
    tx_head: usize,
    tx_tail: usize,
    tx_buf: [TX_CAP]u8,

    // RX ring: written by the SPI ISR, read by the main loop.
    rx_head: usize,
    rx_tail: usize,
    rx_buf: [RX_CAP]u8,

    // Receive parser state.
    rx_cmd: u8,
    frame_len: usize,
    frame: [FRAME_CAP]u8,
    decoded: [FRAME_CAP]u8,

    /// Init handler.
    pub fn init(handlers: Handlers) Panel {
        var panel = Panel{
            .handlers = handlers,
            .panel_id = PANEL_ID_DEFAULT,
            .tx_head = 0,
            .tx_tail = 0,
            .tx_buf = undefined,
            .rx_head = 0,
            .rx_tail = 0,
            .rx_buf = undefined,
            .rx_cmd = 0,
            .frame_len = 0,
            .frame = undefined,
            .decoded = undefined,
        };
        @memset(&panel.tx_buf, 0);
        @memset(&panel.rx_buf, 0);
        @memset(&panel.frame, 0);
        @memset(&panel.decoded, 0);
        return panel;
    }

    /// SPI RX: one byte from the main board.
    pub fn rxByte(self: *Panel, byte: u8) void {
        const tail = self.rx_tail;
        const next = ringAdvance(tail, RX_CAP);
        if (next == self.rx_head) {
            return; // RX ring full: caller should have deasserted ACK
        }
        self.rx_buf[tail] = byte;
        self.rx_tail = next;
    }

    /// SPI TX: next byte to send, or dummy.
    pub fn txByte(self: *Panel) u8 {
        const head = self.tx_head;
        if (head == self.tx_tail) {
            return self.panelStatus(CMD_DUMMY);
        }
        const byte = self.tx_buf[head];
        self.tx_head = ringAdvance(head, TX_CAP);
        return byte;
    }

    /// Parse RX bytes and call handlers. Call from main loop.
    pub fn poll(self: *Panel) void {
        while (self.rx_head != self.rx_tail) {
            const head = self.rx_head;
            const byte = self.rx_buf[head];
            self.rx_head = ringAdvance(head, RX_CAP);
            self.parserFeed(byte);
        }
    }

    /// True when PANEL_ACK can be high.
    pub fn ackReady(self: *const Panel) bool {
        const used = ringUsed(self.rx_head, self.rx_tail, RX_CAP);
        const free = RX_CAP - 1 - used;
        return free > RX_MARGIN;
    }

    // --- Messages from the panel to the main board -----------------------

    pub fn noteOn(self: *Panel, note: u8, velocity: u8) bool {
        return self.txPushEvent(TX_EV_NOTE_ON, note & 0x7F, velocity & 0x7F);
    }

    pub fn noteOff(self: *Panel, note: u8) bool {
        return self.txPushEvent(TX_EV_NOTE_OFF, note & 0x7F, 0);
    }

    pub fn paramChange(self: *Panel, param_id: u8, sub_id: u8, value: u16) bool {
        const frame = [_]u8{
            self.panelStatus(CMD_PARAM),
            param_id & 0x7F,
            sub_id & 0x7F,
            @intCast((value >> 7) & 0x7F),
            @intCast(value & 0x7F),
        };
        return self.txPush(&frame);
    }

    pub fn requestUnitCount(self: *Panel, unit_type_id: u8) bool {
        return self.txPushEvent(TX_EV_REQ_UNIT_COUNT, unit_type_id, 0);
    }

    pub fn requestUnitDesc(self: *Panel, unit_type_id: u8, index: u8) bool {
        return self.txPushEvent(TX_EV_REQ_UNIT_DESC, unit_type_id, index);
    }

    pub fn requestEditParamDesc(self: *Panel, index: u8) bool {
        return self.txPushEvent(TX_EV_REQ_EDIT_PARAM_DESC, PARAM_OSC_TYPE, index);
    }

    pub fn requestValue(self: *Panel, param_id: u8, sub_id: u8) bool {
        return self.txPushEvent(TX_EV_REQ_VALUE, param_id, sub_id);
    }

    pub fn requestSysVersion(self: *Panel) bool {
        return self.txPushEvent(TX_EV_REQ_VALUE, PARAM_SYS_VERSION, 0);
    }

    // --- internals -------------------------------------------------------

    fn panelStatus(self: *const Panel, cmd: u8) u8 {
        return 0xC0 | ((self.panel_id & 0x07) << 3) | (cmd & 0x07);
    }

    fn txPush(self: *Panel, frame: []const u8) bool {
        const head = self.tx_head;
        const tail = self.tx_tail;
        const used = ringUsed(head, tail, TX_CAP);
        const free = TX_CAP - 1 - used;
        if (frame.len > free) {
            return false;
        }
        for (frame, 0..) |byte, i| {
            self.tx_buf[(tail + i) % TX_CAP] = byte;
        }
        self.tx_tail = (tail + frame.len) % TX_CAP;
        return true;
    }

    fn txPushEvent(self: *Panel, event_id: u8, msb: u8, lsb: u8) bool {
        const frame = [_]u8{
            self.panelStatus(CMD_EVENT),
            event_id & 0x7F,
            msb & 0x7F,
            lsb & 0x7F,
        };
        return self.txPush(&frame);
    }

    fn txPushOther(self: *Panel, subcmd: u8, payload: []const u8) bool {
        const total = 3 + payload.len;
        if (total > 8) {
            return false;
        }
        var frame: [8]u8 = undefined;
        frame[0] = self.panelStatus(CMD_OTHER);
        frame[1] = @intCast(total);
        frame[2] = subcmd;
        for (payload, 0..) |byte, i| {
            frame[3 + i] = byte;
        }
        return self.txPush(frame[0..total]);
    }

    fn txPushVersion(self: *Panel) bool {
        return self.txPushOther(TX_OTHER_VERSION, &[_]u8{ 0x01, 0x00 });
    }

    fn txPushBootmode(self: *Panel) bool {
        return self.txPushOther(TX_OTHER_BOOTMODE, &[_]u8{0x00});
    }

    fn txPushAck(self: *Panel) bool {
        return self.txPushOther(TX_OTHER_ACK, &[_]u8{});
    }

    fn parserReset(self: *Panel) void {
        self.rx_cmd = 0;
        self.frame_len = 0;
    }

    fn parserFeed(self: *Panel, byte: u8) void {
        if ((byte & 0x80) != 0) {
            // Status byte. Bit 6/end-mark is deliberately ignored on receive.
            const clean = byte & ~@as(u8, 0x40);
            self.parserReset();
            if (clean == 0xBE) {
                // Panel-ID allocation is accepted regardless of current ID.
                self.rx_cmd = CMD_OTHER;
            } else if ((clean & 0x38) == (self.panel_id << 3)) {
                self.rx_cmd = clean & 0x07;
            }
            return;
        }

        if (self.rx_cmd == 0) {
            return;
        }
        if (self.frame_len >= FRAME_CAP) {
            self.parserReset();
            return;
        }
        self.frame[self.frame_len] = byte;
        self.frame_len += 1;

        switch (self.rx_cmd) {
            CMD_PARAM => {
                if (self.frame_len == 4) {
                    const param_id = self.frame[0] & 0x7F;
                    const sub_id = self.frame[1] & 0x7F;
                    const value: u16 = (@as(u16, self.frame[2] & 0x7F) << 7) |
                        @as(u16, self.frame[3] & 0x7F);
                    if (self.handlers.param_change) |cb| {
                        cb(self.handlers.user, param_id, sub_id, value);
                    }
                    self.parserReset();
                }
            },
            CMD_EVENT, CMD_OTHER => {
                const size: usize = self.frame[0];
                if (size < 3 or (size - 1) > FRAME_CAP) {
                    self.parserReset();
                    return;
                }
                if (self.frame_len >= (size - 1)) {
                    if (self.rx_cmd == CMD_EVENT) {
                        self.handleRxEvent(size);
                    } else {
                        self.handleRxOther(size);
                    }
                    self.parserReset();
                }
            },
            else => self.parserReset(),
        }
    }

    fn handleRxEvent(self: *Panel, size: usize) void {
        const event_id = self.frame[1] & 0x7F;
        const words = if (size >= 3) size - 3 else 0;
        const bytes = unpack7to8(self.decoded[0..], self.frame[2 .. 2 + words]);

        switch (event_id) {
            RX_EV_NOTE_OFF => {
                if (bytes >= 2) {
                    const note = self.decoded[0];
                    if (self.handlers.note_off) |cb| {
                        cb(self.handlers.user, note);
                    }
                }
            },
            RX_EV_NOTE_ON => {
                if (bytes >= 2) {
                    const note = self.decoded[0];
                    const velocity = self.decoded[1];
                    if (self.handlers.note_on) |cb| {
                        cb(self.handlers.user, note, velocity);
                    }
                }
            },
            RX_EV_STEP_TICK => {
                if (self.handlers.step_tick) |cb| {
                    cb(self.handlers.user);
                }
            },
            RX_EV_UNIT_DESC => {
                if (bytes >= 16) {
                    var desc = UnitDesc{
                        .main_id = self.decoded[0],
                        .sub_id = self.decoded[1],
                        .param_count = self.decoded[2],
                        .name = undefined,
                    };
                    for (0..13) |i| {
                        desc.name[i] = self.decoded[3 + i];
                    }
                    if (self.handlers.unit_desc) |cb| {
                        cb(self.handlers.user, &desc);
                    }
                }
            },
            RX_EV_EDIT_PARAM_DESC => {
                if (bytes >= 18) {
                    var desc = EditParamDesc{
                        .main_id = self.decoded[0],
                        .sub_id = self.decoded[1],
                        .value_type = self.decoded[2],
                        .min_value = @bitCast(self.decoded[3]),
                        .max_value = @bitCast(self.decoded[4]),
                        .name = undefined,
                    };
                    for (0..13) |i| {
                        desc.name[i] = self.decoded[5 + i];
                    }
                    if (self.handlers.edit_param_desc) |cb| {
                        cb(self.handlers.user, &desc);
                    }
                }
            },
            RX_EV_VALUE => {
                if (bytes >= 16) {
                    const value = Value{
                        .req_id = self.decoded[0],
                        .main_id = self.decoded[1],
                        .sub_id = self.decoded[2],
                        .value = @as(u16, self.decoded[4]) |
                            (@as(u16, self.decoded[5]) << 8),
                    };
                    if (self.handlers.value) |cb| {
                        cb(self.handlers.user, &value);
                    }
                }
            },
            else => {},
        }
    }

    fn handleRxOther(self: *Panel, size: usize) void {
        const msgid = self.frame[1] & 0x7F;
        switch (msgid) {
            RX_OTHER_SET_PANEL_ID => {
                if (size == 4) {
                    const id = self.frame[2] & 0x07;
                    self.panel_id = id;
                    _ = self.txPushVersion();
                    _ = self.txPushBootmode();
                    if (self.handlers.panel_id_assigned) |cb| {
                        cb(self.handlers.user, id);
                    }
                }
            },
            RX_OTHER_STATUS_REQ => {
                _ = self.txPushBootmode();
            },
            RX_OTHER_ACK_REQ => {
                _ = self.txPushAck();
            },
            else => {},
        }
    }
};

fn ringAdvance(index: usize, capacity: usize) usize {
    const next = index + 1;
    return if (next == capacity) 0 else next;
}

fn ringUsed(head: usize, tail: usize, capacity: usize) usize {
    return if (tail >= head) tail - head else capacity - head + tail;
}

/// Unpack 7-bit words into bytes, little-endian bit stream, LSB first.
/// Returns the number of complete bytes produced: `floor(words * 7 / 8)`.
fn unpack7to8(dst: []u8, src: []const u8) usize {
    const words = src.len;
    const bytes = (words * 7) / 8;
    const count = @min(bytes, dst.len);
    for (dst[0..count]) |*b| {
        b.* = 0;
    }
    for (src, 0..) |raw, w| {
        const value = raw & 0x7F;
        for (0..7) |bit| {
            if (((value >> @intCast(bit)) & 1) == 0) {
                continue;
            }
            const out_bit = w * 7 + bit;
            const byte_index = out_bit / 8;
            if (byte_index < count) {
                dst[byte_index] |= @as(u8, 1) << @intCast(out_bit % 8);
            }
        }
    }
    return count;
}
