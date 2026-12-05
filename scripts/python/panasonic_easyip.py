#!/usr/bin/env python3
"""
Panasonic PTZ (AW-HE / AW-UE) – recherche et changement d'adresse IP par MAC.
Protocole déduit d'une capture Wireshark d'EasyIP Setup Tool Plus.

  python3 panasonic_easyip.py selftest
  python3 panasonic_easyip.py scan [--seconds 6] [--iface en0]
  python3 panasonic_easyip.py set --mac A8:13:74:BF:84:2C --ip 10.0.0.50 [--mask 255.255.255.0] [--gw 10.0.0.1]
"""
import argparse, socket, struct, sys, time

PORT_PC, PORT_CAM = 10669, 10670
BLOCK_STD = bytes.fromhex("20111e11231f1e1913000002000000000000000000000000")
BLOCK_GET = bytes.fromhex("20111e11231f1e1913000000010000000000000000000000")
T_ANNOUNCE, T_SET, T_ACK, T_APPLY, T_GET, T_INFO = 0x0001, 0x0002, 0x0003, 0x0004, 0x000D, 0x000E
GET_TAGS = [0x20,0x21,0x22,0x23,0x25,0x28,0x40,0x41,0x42,0x44,0xA5,0xA6,0xA7,0xA8,0xAD,0xB3,0xB4,0xB7,0xB8]
SET_TAGS = [0x20,0x21,0x22,0x23,0x25,0x40,0x41,0x42,0x44,0xA0,0xA1,0xA2,0xA3,0xA6]

def mac_b(s): return bytes(int(x, 16) for x in s.replace('-', ':').split(':'))
def mac_s(b): return ':'.join('%02X' % x for x in b)
def ip_b(s): return socket.inet_aton(s)
def ip_s(b): return socket.inet_ntoa(b)

def checksum(raw): return (sum(raw) + 1) & 0xFFFF

def build(msg_type, dst_mac, src_mac, src_ip, seq, body=b'', block=BLOCK_STD, length=None):
    if length is None: length = len(body)
    pkt = (b'\x00\x01' + struct.pack('>HH', length, msg_type) + dst_mac + src_mac + ip_b(src_ip)
           + struct.pack('>H', seq) + block + body + b'\xff\xff')
    return pkt + struct.pack('>H', checksum(pkt))

def tlv(tag, val): return struct.pack('>HH', tag, len(val)) + val

def parse(pkt):
    """-> dict(type, dst, src, ip, seq, tags{tag: bytes}) ou None si invalide."""
    if len(pkt) < 52 or pkt[:2] != b'\x00\x01' or pkt[-4:-2] != b'\xff\xff': return None
    if struct.unpack('>H', pkt[-2:])[0] != checksum(pkt[:-2]): return None
    d = dict(type=struct.unpack('>H', pkt[4:6])[0], dst=pkt[6:12], src=pkt[12:18],
             ip=ip_s(pkt[18:22]), seq=struct.unpack('>H', pkt[22:24])[0], tags={})
    off = 58 if d['type'] in (T_ANNOUNCE, T_INFO, T_SET) else 48
    end = len(pkt) - 4
    while off + 4 <= end:
        tag, ln = struct.unpack_from('>HH', pkt, off)
        d['tags'][tag] = pkt[off+4:off+4+ln]; off += 4 + ln
    return d

def camera_info(d):
    t = d['tags']; s = lambda k: t.get(k, b'').split(b'\0')[0].decode('ascii', 'replace')
    return dict(mac=mac_s(d['dst']), ip=ip_s(t[0x20]) if 0x20 in t else d['ip'],
                mask=ip_s(t[0x21]) if 0x21 in t else '', gw=ip_s(t[0x22]) if 0x22 in t else '',
                model=s(0xA7), title=s(0xA8), tags=t)

def build_get(pc_mac, pc_ip):
    body = tlv(0xFFF0, b''.join(struct.pack('>H', x) for x in GET_TAGS))
    return build(T_GET, b'\0'*6, pc_mac, pc_ip, 0, body, BLOCK_GET)

def build_set(cam, pc_mac, pc_ip, new_ip, mask, gw):
    t = dict(cam['tags'])
    for k, v in ((0x20, new_ip), (0xA0, new_ip)): t[k] = ip_b(v)
    for k in (0x21, 0xA1): t[k] = ip_b(mask)
    for k in (0x22, 0xA2): t[k] = ip_b(gw)
    t.setdefault(0x23, b'\0'*8); t.setdefault(0xA3, b'\0'*8)
    t.setdefault(0x25, b'\x00\x50'); t.setdefault(0x44, b'\x00\x50')
    t.setdefault(0x40, b'\0'*16); t.setdefault(0x41, b'\0'*16); t.setdefault(0x42, b'\0'*32)
    t.setdefault(0xA6, b'\x92')
    body = b'\x00\x00\x00\x01\x03\x00\x01\x00\x01\x00' + b''.join(tlv(k, t[k]) for k in SET_TAGS)
    return build(T_SET, mac_b(cam['mac']), pc_mac, pc_ip, 1, body)

def build_apply(cam_mac, pc_mac, pc_ip):
    return build(T_APPLY, mac_b(cam_mac), pc_mac, pc_ip, 2, b'', length=0x30)

# ---------------------------------------------------------------- réseau
def open_sock(iface=None, listen_port=PORT_PC):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    if hasattr(socket, 'SO_REUSEPORT'): s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEPORT, 1)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    if iface and sys.platform == 'darwin':
        s.setsockopt(socket.IPPROTO_IP, 25, socket.if_nametoindex(iface))   # IP_BOUND_IF
    s.bind(('', listen_port)); return s

def collect(sock, seconds, found):
    end = time.time() + seconds
    while time.time() < end:
        sock.settimeout(max(0.05, end - time.time()))
        try: data, _ = sock.recvfrom(2048)
        except socket.timeout: break
        d = parse(data)
        if d and d['type'] in (T_ANNOUNCE, T_INFO) and 0x20 in d['tags']:
            c = camera_info(d); found[c['mac']] = c

def local_identity(iface):
    import subprocess, re
    try: out = subprocess.run(['ifconfig', iface], capture_output=True, text=True).stdout
    except OSError: out = ''
    m = re.search(r'ether ([0-9a-f:]{17})', out); i = re.search(r'inet (\d+\.\d+\.\d+\.\d+)', out)
    return (mac_b(m.group(1)) if m else b'\0'*6), (i.group(1) if i else '0.0.0.0')

def main():
    ap = argparse.ArgumentParser(); ap.add_argument('cmd', choices=['scan', 'set', 'selftest'])
    ap.add_argument('--seconds', type=float, default=6); ap.add_argument('--iface', default='en0')
    ap.add_argument('--dest', default='255.255.255.255'); ap.add_argument('--mac'); ap.add_argument('--ip')
    ap.add_argument('--mask', default='255.255.255.0'); ap.add_argument('--gw')
    a = ap.parse_args()
    if a.cmd == 'selftest': import selftest; return selftest.run()
    pc_mac, pc_ip = local_identity(a.iface)
    s = open_sock(a.iface); found = {}
    s.sendto(build_get(pc_mac, pc_ip), (a.dest, PORT_CAM)); collect(s, a.seconds, found)
    if a.cmd == 'scan':
        for c in found.values(): print(f"{c['mac']}  {c['ip']:15} {c['mask']:15} {c['gw']:15} {c['model']}  {c['title']}")
        if not found: print("Aucune caméra détectée.")
        return
    cam = found.get(a.mac.upper().replace('-', ':'))
    if not cam: sys.exit("Caméra introuvable (relancez 'scan').")
    s.sendto(build_set(cam, pc_mac, pc_ip, a.ip, a.mask, a.gw or cam['gw']), (a.dest, PORT_CAM))
    for _ in range(2): time.sleep(0.1); s.sendto(build_set(cam, pc_mac, pc_ip, a.ip, a.mask, a.gw or cam['gw']), (a.dest, PORT_CAM))
    for _ in range(10): time.sleep(0.11); s.sendto(build_apply(cam['mac'], pc_mac, pc_ip), (a.dest, PORT_CAM))
    found.clear(); time.sleep(1); s.sendto(build_get(pc_mac, pc_ip), (a.dest, PORT_CAM)); collect(s, a.seconds, found)
    c = found.get(cam['mac']); print("Nouvelle IP :", c['ip'] if c else "non confirmée (vérifiez avec 'scan')")

if __name__ == '__main__': main()
