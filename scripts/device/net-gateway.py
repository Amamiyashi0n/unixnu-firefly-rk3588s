#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause-Patent
# Zero-sudo Userspace SLIRP / Layer-3 IPv4 NAT Gateway for Firefly RK3588S macOS Sequoia XNU utun.
import asyncio
import collections
import os
import random
import signal
import socket
import struct
import subprocess
import sys
import time

GW_IP = '10.241.0.1'
CLIENT_IP = '10.241.0.2'
GW_IP_B = socket.inet_aton(GW_IP)
CLIENT_IP_B = socket.inet_aton(CLIENT_IP)
ADB_PORT = int(os.environ.get('FIREFLY_NETD_PORT', '17358'))
ADB_SERIAL = os.environ.get('FIREFLY_ADB_SERIAL', '522485aca1eb578e')
UPSTREAM_DNS = ('1.1.1.1', 53)
FALLBACK_DNS = ('8.8.8.8', 53)

BENCH_PAYLOAD = bytes(((i * 131 + 17) & 0xFF) for i in range(4 * 1024 * 1024))

def checksum(data: bytes) -> int:
    if len(data) & 1:
        data = data + b'\x00'
    s = sum(struct.unpack(f'!{len(data) // 2}H', data))
    s = (s & 0xFFFF) + (s >> 16)
    s = (s & 0xFFFF) + (s >> 16)
    return (~s) & 0xFFFF

def seq_diff(a: int, b: int) -> int:
    d = (a - b) & 0xFFFFFFFF
    return d - 0x100000000 if d >= 0x80000000 else d

_ip_id = 1
def build_ipv4(src_b: bytes, dst_b: bytes, proto: int, payload: bytes) -> bytes:
    global _ip_id
    _ip_id = (_ip_id + 1) & 0xFFFF
    tlen = 20 + len(payload)
    h0 = struct.pack('!BBHHHBBH4s4s', 0x45, 0, tlen, _ip_id, 0x4000, 64, proto, 0, src_b, dst_b)
    cs = checksum(h0)
    h = struct.pack('!BBHHHBBH4s4s', 0x45, 0, tlen, _ip_id, 0x4000, 64, proto, cs, src_b, dst_b)
    return h + payload

def build_udp(src_b: bytes, dst_b: bytes, sport: int, dport: int, data: bytes) -> bytes:
    ulen = 8 + len(data)
    pseudo = struct.pack('!4s4sBBH', src_b, dst_b, 0, 17, ulen)
    uh0 = struct.pack('!HHHH', sport, dport, ulen, 0)
    cs = checksum(pseudo + uh0 + data)
    if cs == 0:
        cs = 0xFFFF
    return build_ipv4(src_b, dst_b, 17, struct.pack('!HHHH', sport, dport, ulen, cs) + data)

def build_tcp(src_b: bytes, dst_b: bytes, sport: int, dport: int,
              seq: int, ack: int, flags: int, win: int = 65535,
              opts: bytes = b'', data: bytes = b'') -> bytes:
    doff = (20 + len(opts)) // 4
    th0 = struct.pack('!HHIIBBHHH', sport, dport, seq & 0xFFFFFFFF, ack & 0xFFFFFFFF,
                      doff << 4, flags, win & 0xFFFF, 0, 0) + opts
    pseudo = struct.pack('!4s4sBBH', src_b, dst_b, 0, 6, len(th0) + len(data))
    cs = checksum(pseudo + th0 + data)
    th = struct.pack('!HHIIBBHHH', sport, dport, seq & 0xFFFFFFFF, ack & 0xFFFFFFFF,
                     doff << 4, flags, win & 0xFFFF, cs, 0) + opts
    return build_ipv4(src_b, dst_b, 6, th + data)

class UdpNatProtocol(asyncio.DatagramProtocol):
    def __init__(self, gw, client_ip_b, client_port, remote_ip_b, remote_port):
        self.gw = gw
        self.client_ip_b = client_ip_b
        self.client_port = client_port
        self.remote_ip_b = remote_ip_b
        self.remote_port = remote_port
        self.transport = None
        self.last_used = time.monotonic()

    def connection_made(self, transport):
        self.transport = transport

    def datagram_received(self, data, addr):
        self.last_used = time.monotonic()
        pkt = build_udp(self.remote_ip_b, self.client_ip_b, self.remote_port, self.client_port, data)
        self.gw.send_ip(pkt)

class TcpFlow:
    def __init__(self, gw, key, client_ip_b, sport, dst_ip_b, dst_ip_str, dport, isn):
        self.gw = gw
        self.key = key
        self.client_ip_b = client_ip_b
        self.sport = sport
        self.dst_ip_b = dst_ip_b
        self.dst_ip_str = dst_ip_str
        self.dport = dport
        self.client_nxt = (isn + 1) & 0xFFFFFFFF
        self.server_isn = random.randint(0x10000000, 0x7FFFFFFF)
        self.server_una = self.server_isn
        self.server_nxt = self.server_isn
        self.peer_win = 65535
        self.state = 'CONNECTING'
        self.closed = False
        self.got_fin = False
        self.sent_fin = False
        self.reader = None
        self.writer = None
        self.unacked = collections.deque()  # (seq, slen, flags, opts, data, ts)
        self.ack_ev = asyncio.Event()
        self.bench_mode = (dst_ip_str == GW_IP and dport == 17359)
        self.bench_buf = bytearray()
        self.bench_trig = asyncio.Event()
        self.tasks = [asyncio.create_task(self._run())]

    def _emit_seg(self, seq, flags, opts=b'', data=b'', record=True):
        pkt = build_tcp(self.dst_ip_b, self.client_ip_b, self.dport, self.sport,
                        seq, self.client_nxt, flags, 65535, opts, data)
        self.gw.send_ip(pkt)
        if record:
            slen = len(data) + (1 if (flags & 0x03) else 0)
            if slen > 0:
                self.unacked.append([seq & 0xFFFFFFFF, slen, flags, opts, data, time.monotonic()])

    async def _rtx_loop(self):
        while not self.closed:
            await asyncio.sleep(0.20)
            if self.unacked:
                seg = self.unacked[0]
                if time.monotonic() - seg[5] >= 0.25:
                    seg[5] = time.monotonic()
                    self._emit_seg(seg[0], seg[2], seg[3], seg[4], record=False)

    async def _stream_bytes_to_client(self, payload: bytes):
        mv = memoryview(payload)
        off = 0
        total = len(payload)
        while off < total and not self.closed:
            chunk = bytes(mv[off:off + 1400])
            while not self.closed:
                inflight = seq_diff(self.server_nxt, self.server_una)
                wnd = max(1400, min(self.peer_win, 49152))
                if inflight + len(chunk) <= wnd:
                    break
                self.ack_ev.clear()
                try:
                    await asyncio.wait_for(self.ack_ev.wait(), timeout=0.18)
                except asyncio.TimeoutError:
                    if self.unacked:
                        seg = self.unacked[0]
                        seg[5] = time.monotonic()
                        self._emit_seg(seg[0], seg[2], seg[3], seg[4], record=False)
            if self.closed:
                return
            seq = self.server_nxt
            self.server_nxt = (self.server_nxt + len(chunk)) & 0xFFFFFFFF
            self._emit_seg(seq, 0x18, b'', chunk, record=True)
            off += len(chunk)

    async def _run(self):
        try:
            if not self.bench_mode:
                try:
                    self.reader, self.writer = await asyncio.wait_for(
                        asyncio.open_connection(self.dst_ip_str, self.dport), timeout=8.0
                    )
                except Exception:
                    rst = build_tcp(self.dst_ip_b, self.client_ip_b, self.dport, self.sport,
                                    0, self.client_nxt, 0x14, 0)
                    self.gw.send_ip(rst)
                    self.close()
                    return
            self.state = 'SYN_RECEIVED'
            syn_opts = b'\x02\x04\x05\x8c'
            seq = self.server_nxt
            self.server_nxt = (self.server_nxt + 1) & 0xFFFFFFFF
            self._emit_seg(seq, 0x12, syn_opts, b'', record=True)
            self.tasks.append(asyncio.create_task(self._rtx_loop()))

            if self.bench_mode:
                await asyncio.wait_for(self.bench_trig.wait(), timeout=15.0)
                await self._stream_bytes_to_client(BENCH_PAYLOAD)
            else:
                while not self.closed:
                    data = await self.reader.read(32768)
                    if not data:
                        break
                    await self._stream_bytes_to_client(data)

            if not self.closed and not self.sent_fin:
                self.sent_fin = True
                fseq = self.server_nxt
                self.server_nxt = (self.server_nxt + 1) & 0xFFFFFFFF
                self._emit_seg(fseq, 0x11, b'', b'', record=True)
                t_end = time.monotonic() + 4.0
                while self.unacked and not self.closed and time.monotonic() < t_end:
                    self.ack_ev.clear()
                    try:
                        await asyncio.wait_for(self.ack_ev.wait(), timeout=0.3)
                    except asyncio.TimeoutError:
                        pass
        except Exception:
            pass
        finally:
            await asyncio.sleep(0.2)
            self.close()

    def on_packet(self, seq: int, ack: int, flags: int, win: int, payload: bytes):
        if self.closed:
            return
        if flags & 0x04:
            self.close()
            return
        if (flags & 0x02) and not (flags & 0x10):
            if self.state != 'CONNECTING' and self.unacked:
                seg = self.unacked[0]
                self._emit_seg(seg[0], seg[2], seg[3], seg[4], record=False)
            return
        if self.state == 'CONNECTING':
            return
        if flags & 0x10:
            self.peer_win = win
            if seq_diff(ack, self.server_una) > 0 and seq_diff(self.server_nxt, ack) >= 0:
                self.server_una = ack
                while self.unacked:
                    seg_end = (self.unacked[0][0] + self.unacked[0][1]) & 0xFFFFFFFF
                    if seq_diff(ack, seg_end) >= 0:
                        self.unacked.popleft()
                    else:
                        break
                if self.state == 'SYN_RECEIVED' and seq_diff(self.server_una, self.server_isn) >= 1:
                    self.state = 'ESTABLISHED'
                self.ack_ev.set()

        need_ack = False
        if payload:
            d = seq_diff(self.client_nxt, seq)
            if 0 <= d < len(payload):
                new_b = payload[d:]
                self.client_nxt = (self.client_nxt + len(new_b)) & 0xFFFFFFFF
                need_ack = True
                if self.bench_mode:
                    self.bench_buf.extend(new_b)
                    if b'BENCH_4MB' in self.bench_buf:
                        self.bench_trig.set()
                elif self.writer is not None:
                    self.writer.write(new_b)
            else:
                need_ack = True

        if (flags & 0x01) and not self.got_fin:
            if seq_diff((seq + len(payload)) & 0xFFFFFFFF, self.client_nxt) == 0:
                self.got_fin = True
                self.client_nxt = (self.client_nxt + 1) & 0xFFFFFFFF
                need_ack = True
                if self.bench_mode:
                    self.bench_trig.set()
                elif self.writer is not None and self.writer.can_write_eof():
                    try:
                        self.writer.write_eof()
                    except Exception:
                        pass

        if need_ack:
            self._emit_seg(self.server_nxt, 0x10, b'', b'', record=False)

    def close(self):
        if self.closed:
            return
        self.closed = True
        self.ack_ev.set()
        self.bench_trig.set()
        self.gw.tcp_flows.pop(self.key, None)
        if self.writer is not None:
            try:
                self.writer.close()
            except Exception:
                pass
        for t in self.tasks:
            if t is not asyncio.current_task():
                t.cancel()

class SlirpGateway:
    def __init__(self):
        self.writer = None
        self.tcp_flows = {}
        self.udp_flows = {}

    def send_ip(self, pkt: bytes):
        if self.writer is None or len(pkt) > 1600:
            return
        try:
            self.writer.write(b'FN' + struct.pack('!H', len(pkt)) + pkt)
        except Exception:
            pass

    async def _handle_icmp_ext(self, src_b: bytes, dst_b: bytes, dst_str: str, icmp_pkt: bytes):
        ident, seq = struct.unpack_from('!HH', icmp_pkt, 4)
        payload = icmp_pkt[8:]
        loop = asyncio.get_running_loop()
        s = None
        try:
            s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_ICMP)
            s.setblocking(False)
            req = struct.pack('!BBHHH', 8, 0, 0, ident, seq) + payload
            await loop.sock_sendto(s, req, (dst_str, 0))
            rep = await asyncio.wait_for(loop.sock_recv(s, 2048), timeout=2.5)
            if len(rep) >= 8 and rep[0] == 0:
                r_seq = struct.unpack_from('!H', rep, 6)[0]
                r_pay = rep[8:]
                ic0 = struct.pack('!BBHHH', 0, 0, 0, ident, r_seq) + r_pay
                cs = checksum(ic0)
                ic = struct.pack('!BBHHH', 0, 0, cs, ident, r_seq) + r_pay
                self.send_ip(build_ipv4(dst_b, src_b, 1, ic))
        except Exception:
            pass
        finally:
            if s is not None:
                s.close()

    async def _handle_dns(self, src_b: bytes, sport: int, query: bytes):
        loop = asyncio.get_running_loop()
        for server in (UPSTREAM_DNS, FALLBACK_DNS):
            s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            s.setblocking(False)
            try:
                await loop.sock_sendto(s, query, server)
                resp = await asyncio.wait_for(loop.sock_recv(s, 1472), timeout=2.0)
                self.send_ip(build_udp(GW_IP_B, src_b, 53, sport, resp))
                return
            except Exception:
                pass
            finally:
                s.close()

    async def _forward_udp(self, key, src_b, sport, dst_b, dst_str, dport, data):
        proto = self.udp_flows.get(key)
        if proto is None or proto.transport is None or proto.transport.is_closing():
            loop = asyncio.get_running_loop()
            p = UdpNatProtocol(self, src_b, sport, dst_b, dport)
            try:
                await loop.create_datagram_endpoint(lambda: p, remote_addr=(dst_str, dport))
            except Exception:
                return
            self.udp_flows[key] = p
            proto = p
        proto.last_used = time.monotonic()
        proto.transport.sendto(data)

    def handle_ipv4(self, pkt: bytes):
        if len(pkt) < 20 or (pkt[0] >> 4) != 4:
            return
        ihl = (pkt[0] & 0x0F) * 4
        tlen = struct.unpack_from('!H', pkt, 2)[0]
        if ihl < 20 or len(pkt) < tlen or tlen < ihl:
            return
        pkt = pkt[:tlen]
        proto = pkt[9]
        src_b = pkt[12:16]
        dst_b = pkt[16:20]
        dst_str = socket.inet_ntoa(dst_b)
        body = pkt[ihl:]

        if proto == 1 and len(body) >= 8:
            if body[0] == 8 and body[1] == 0:
                if dst_str == GW_IP:
                    rep0 = b'\x00\x00\x00\x00' + body[4:]
                    cs = checksum(rep0)
                    rep = b'\x00\x00' + struct.pack('!H', cs) + body[4:]
                    self.send_ip(build_ipv4(dst_b, src_b, 1, rep))
                else:
                    asyncio.create_task(self._handle_icmp_ext(src_b, dst_b, dst_str, body))
        elif proto == 17 and len(body) >= 8:
            sport, dport, ulen, _ = struct.unpack_from('!HHHH', body, 0)
            udata = body[8:ulen]
            if dst_str == GW_IP and dport == 53:
                asyncio.create_task(self._handle_dns(src_b, sport, udata))
            else:
                key = (src_b, sport, dst_b, dport)
                asyncio.create_task(self._forward_udp(key, src_b, sport, dst_b, dst_str, dport, udata))
        elif proto == 6 and len(body) >= 20:
            sport, dport, seq, ack, off_byte, flags, win = struct.unpack_from('!HHIIBBH', body, 0)
            thl = (off_byte >> 4) * 4
            if thl < 20 or len(body) < thl:
                return
            tdata = body[thl:]
            key = (src_b, sport, dst_b, dport)
            flow = self.tcp_flows.get(key)
            if (flags & 0x02) and not (flags & 0x10):
                if flow is not None and flow.state == 'CONNECTING':
                    return
                if flow is not None:
                    flow.close()
                self.tcp_flows[key] = TcpFlow(self, key, src_b, sport, dst_b, dst_str, dport, seq)
            elif flow is not None:
                flow.on_packet(seq, ack, flags, win, tdata)
            elif not (flags & 0x04):
                rseq = ack if (flags & 0x10) else 0
                rflags = 0x04 if (flags & 0x10) else 0x14
                rack = 0 if (flags & 0x10) else ((seq + len(tdata) + (1 if (flags & 0x03) else 0)) & 0xFFFFFFFF)
                self.send_ip(build_tcp(dst_b, src_b, dport, sport, rseq, rack, rflags, 0))

    async def run_forever(self):
        while True:
            try:
                subprocess.run(['adb', '-s', ADB_SERIAL, 'forward', f'tcp:{ADB_PORT}', f'tcp:{ADB_PORT}'],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5)
                reader, writer = await asyncio.wait_for(asyncio.open_connection('127.0.0.1', ADB_PORT), timeout=5.0)
                sock = writer.get_extra_info('socket')
                if sock is not None:
                    sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
                self.writer = writer
                writer.write(b'FN\x00\x00')
                await writer.drain()
                print(f'[net-gateway] Connected to firefly-netd on 127.0.0.1:{ADB_PORT} ({CLIENT_IP} <-> {GW_IP})', flush=True)
                while True:
                    hdr = await reader.readexactly(4)
                    if hdr[:2] != b'FN':
                        raise RuntimeError('Framing header mismatch')
                    plen = struct.unpack('!H', hdr[2:4])[0]
                    if plen > 0:
                        pkt = await reader.readexactly(plen)
                        self.handle_ipv4(pkt)
            except asyncio.CancelledError:
                break
            except Exception as e:
                if self.writer is not None:
                    try:
                        self.writer.close()
                    except Exception:
                        pass
                    self.writer = None
                for fl in list(self.tcp_flows.values()):
                    fl.close()
                await asyncio.sleep(1.5)

def main():
    gw = SlirpGateway()
    loop = asyncio.new_event_loop()
    asyncio.set_event_loop(loop)
    task = loop.create_task(gw.run_forever())
    for sig in (signal.SIGINT, signal.SIGTERM):
        loop.add_signal_handler(sig, task.cancel)
    try:
        loop.run_until_complete(task)
    except asyncio.CancelledError:
        pass

if __name__ == '__main__':
    main()
