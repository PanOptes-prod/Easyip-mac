#!/usr/bin/env python3
"""Simulateur de caméras Panasonic pour tester EasyIP Mac sans matériel.

    python3 scripts/fake_camera.py            # 2 caméras : une hors réseau, une dans 192.168.0.x
    python3 scripts/fake_camera.py --locked   # caméras « allumées depuis plus de 20 min » (refusent le SET)
    python3 scripts/fake_camera.py --iface en7  # interface réseau à utiliser (en0 par défaut)

Répond aux recherches (GET), accuse les SET et applique la nouvelle IP au APPLY,
comme l'AW-HE40 de la capture d'origine. Écoute sur UDP 10670, répond en broadcast sur 10669.
"""
import socket, struct, sys, time

ANNOUNCE = bytes.fromhex('000101750001a81374bf842c00000000000000000000000020111e11231f1e19130000020000000000000000000000000000000102000100010000200004c0a800e000210004ffffff0000220004c0a800fe00230008000000000000000000250002005000400010fe80000000000000aa1374fffebf842c004100100000000000000000000000000000000000420020000000000000000000000000000000000000000000000000000000000000000000440002005000450002008000a00004c0a800e000a10004ffffff0000a20004c0a800fe00a30008000000000000000000a400047fffffff00a600019200a7001041572d484534302d340000000000000000a8001043414d3a48453430000000000000000000a900100100000000000000000000000000000000aa00100000000000000000000000000000000000b100280000000000000000000000000000000000000000000000000000000000000000000000000000000000b200280000000000000000000000000000000000000000000000000000000000000000000000000000000000b40002000000b500010000b6000192ffff323f')


def checksum(b):
    return (sum(b) + 1) & 0xFFFF


def tlvs(p, off):
    end, out = len(p) - 4, []
    while off + 4 <= end:
        tag, ln = struct.unpack('>HH', p[off:off + 4])
        out.append([tag, p[off + 4:off + 4 + ln]])
        off += 4 + ln
    return out


TEMPLATE = tlvs(ANNOUNCE, 58)
PREFIX = ANNOUNCE[48:58]


def ipb(s):
    return bytes(int(x) for x in s.split('.'))


def name16(s):
    return s.encode()[:16].ljust(16, b'\0')


class Cam:
    def __init__(self, mac, ip, mask, gw, model, title):
        self.mac, self.ip, self.mask, self.gw, self.model, self.title = bytes.fromhex(mac.replace(':', '')), ip, mask, gw, model, title
        self.pending = None

    def packet(self, ptype=0x0001):
        repl = {0x20: ipb(self.ip), 0xA0: ipb(self.ip), 0x21: ipb(self.mask), 0xA1: ipb(self.mask),
                0x22: ipb(self.gw), 0xA2: ipb(self.gw), 0xA7: name16(self.model), 0xA8: name16(self.title)}
        body = PREFIX + b''.join(struct.pack('>HH', t, len(repl.get(t, v))) + repl.get(t, v) for t, v in TEMPLATE)
        head = ANNOUNCE[:48]
        p = head[:2] + struct.pack('>HH', len(body), ptype) + self.mac + head[12:48] + body + b'\xff\xff'
        return p + struct.pack('>H', checksum(p))


def main():
    locked = '--locked' in sys.argv
    cams = [Cam('A8:13:74:00:00:01', '10.20.30.40', '255.255.255.0', '10.20.30.1', 'AW-UE150', 'CAM:SCENE'),
            Cam('A8:13:74:00:00:02', '192.168.0.61', '255.255.255.0', '192.168.0.254', 'AW-HE40-4', 'CAM:PUBLIC')]
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEPORT, 1)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    iface = sys.argv[sys.argv.index('--iface') + 1] if '--iface' in sys.argv else 'en0'
    s.setsockopt(socket.IPPROTO_IP, 25, struct.pack('I', socket.if_nametoindex(iface)))  # IP_BOUND_IF
    s.bind(('', 10670))
    s.settimeout(1.0)
    out = ('255.255.255.255', 10669)
    last = 0
    print('Caméras simulées :', ', '.join(f'{c.model} {c.ip}' for c in cams), '(verrouillées)' if locked else '', flush=True)
    while True:
        if time.time() - last > 5:  # annonce périodique, comme les vraies caméras
            for c in cams:
                s.sendto(c.packet(0x0001), out)
            last = time.time()
        try:
            p, _ = s.recvfrom(2048)
        except socket.timeout:
            continue
        if len(p) < 52 or checksum(p[:-2]) != struct.unpack('>H', p[-2:])[0]:
            continue
        ptype, dst = struct.unpack('>H', p[4:6])[0], p[6:12]
        if ptype == 0x000D:
            for c in cams:
                s.sendto(c.packet(0x000E), out)
        for c in cams:
            if dst != c.mac:
                continue
            if ptype == 0x0002 and not locked:
                t = dict((k, v) for k, v in tlvs(p, 58))
                c.pending = tuple('.'.join(map(str, t[k])) for k in (0x20, 0x21, 0x22))
                ack = p[:2] + b'\x00\x00\x00\x03' + c.mac + p[12:48] + b'\xff\xff'
                s.sendto(ack + struct.pack('>H', checksum(ack)), out)
            elif ptype == 0x0004 and c.pending:
                print(f'{c.model} : {c.ip} -> {c.pending[0]}', flush=True)
                c.ip, c.mask, c.gw = c.pending
                c.pending = None
                s.sendto(c.packet(0x0001), out)


if __name__ == '__main__':
    main()
