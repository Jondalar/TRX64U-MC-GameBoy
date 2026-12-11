# SPDX-License-Identifier: CERN-OHL-S-2.0
# The BIOS's compressed formats as GBATEK ("BIOS Decompression Functions") documents them: encoders that make the bench's input, and
# decoders, written separately, that check every encoder's output before the bench uses it (a wrong encoder would otherwise look like a
# wrong core).
import heapq


def lz77(data):
    """LZ77UnComp's format (type 1): greedy, matches of 3..18 bytes at distance 1..4096"""
    out = bytearray([0x10]) + len(data).to_bytes(3, "little")
    i = 0
    while i < len(data):
        flags, block = 0, bytearray()
        for bit in range(8):
            if i >= len(data):
                break
            best, bd = 0, 0
            for d in range(1, min(i, 4096) + 1):
                n = 0
                while n < 18 and i + n < len(data) and data[i + n] == data[i - d + n]:
                    n += 1
                if n > best:
                    best, bd = n, d
            if best >= 3:
                flags |= 0x80 >> bit
                block += bytes([(best - 3) << 4 | (bd - 1) >> 8, (bd - 1) & 0xFF])
                i += best
            else:
                block.append(data[i])
                i += 1
        out += bytes([flags]) + block
    while len(out) % 4:
        out.append(0)
    return bytes(out)


def un_lz77(src):
    assert src[0] == 0x10
    n, i, out = int.from_bytes(src[1:4], "little"), 4, bytearray()
    while len(out) < n:
        flags = src[i]; i += 1
        for bit in range(8):
            if len(out) >= n:
                break
            if flags & 0x80 >> bit:
                ln, d = (src[i] >> 4) + 3, ((src[i] & 15) << 8 | src[i + 1]) + 1
                i += 2
                for _ in range(ln):
                    out.append(out[-d])
            else:
                out.append(src[i]); i += 1
    return bytes(out[:n])


def rl(data):
    """RLUnComp's format (type 3): runs of 3..130 equal bytes, else literal stretches of 1..128"""
    out = bytearray([0x30]) + len(data).to_bytes(3, "little")
    i = 0
    while i < len(data):
        r = 1
        while i + r < len(data) and r < 130 and data[i + r] == data[i]:
            r += 1
        if r >= 3:
            out += bytes([0x80 | (r - 3), data[i]])
            i += r
            continue
        j = i
        while j < len(data) and j - i < 128:
            if j + 2 < len(data) and data[j] == data[j + 1] == data[j + 2]:
                break
            j += 1
        out += bytes([j - i - 1]) + data[i:j]
        i = j
    while len(out) % 4:
        out.append(0)
    return bytes(out)


def un_rl(src):
    assert src[0] == 0x30
    n, i, out = int.from_bytes(src[1:4], "little"), 4, bytearray()
    while len(out) < n:
        f = src[i]; i += 1
        if f & 0x80:
            out += bytes([src[i]]) * ((f & 0x7F) + 3); i += 1
        else:
            out += src[i:i + (f & 0x7F) + 1]; i += (f & 0x7F) + 1
    return bytes(out[:n])


def huffman(data):
    """HuffUnComp's format (type 2, 8-bit data): the tree table after the header, nodes in pairs, the bit stream in 32-bit words read
    from bit 31 down"""
    freq = {}
    for b in data:
        freq[b] = freq.get(b, 0) + 1
    heap = [(f, k, ("leaf", b)) for k, (b, f) in enumerate(sorted(freq.items()))]
    if len(heap) == 1:
        heap.append((0, len(heap), ("leaf", heap[0][2][1] ^ 1)))
    heapq.heapify(heap)
    k = len(heap)
    while len(heap) > 1:
        a, b = heapq.heappop(heap), heapq.heappop(heap)
        heapq.heappush(heap, (a[0] + b[0], k, ("node", a[2], b[2])))
        k += 1
    root = heap[0][2]
    codes = {}

    def walk(n, c):
        if n[0] == "leaf":
            codes[n[1]] = c
        else:
            walk(n[1], c + "0"); walk(n[2], c + "1")
    walk(root, "")
    # the table: byte 0 is the size byte, byte 1 the root; every inner node's children are a pair placed breadth first
    table = [None, None]
    queue = [(1, root)]
    while queue:
        pos, n = queue.pop(0)
        if n[0] == "leaf":
            table[pos] = n[1]
            continue
        pair = len(table)
        table += [None, None]
        off = (pair - ((pos & ~1) + 2)) // 2
        assert 0 <= off < 64, "huffman: the tree is too wide for 6-bit offsets"
        table[pos] = off | (0x80 if n[1][0] == "leaf" else 0) | (0x40 if n[2][0] == "leaf" else 0)
        queue += [(pair, n[1]), (pair + 1, n[2])]
    while len(table) % 4:
        table.append(0)
    table[0] = len(table) // 2 - 1
    bits = "".join(codes[b] for b in data)
    bits += "0" * (-len(bits) % 32)
    stream = b"".join(int(bits[i:i + 32], 2).to_bytes(4, "little") for i in range(0, len(bits), 32))
    return bytes([0x28]) + len(data).to_bytes(3, "little") + bytes(table) + stream


def un_huffman(src):
    assert src[0] == 0x28
    n = int.from_bytes(src[1:4], "little")
    tsize = (src[4] + 1) * 2
    tree = 4                                             # the table's first byte (the size byte) is at offset 4: node k at 4 + k
    i = 4 + tsize
    out, pos = bytearray(), 5
    while len(out) < n:
        w = int.from_bytes(src[i:i + 4], "little"); i += 4
        for b in range(31, -1, -1):
            node = src[pos]
            pair = ((pos - tree) & ~1) + 2 + (node & 0x3F) * 2 + tree      # the table starts 4-aligned: parity as GBATEK's address
            bit = w >> b & 1
            child = pair + bit
            if node & (0x80 if bit == 0 else 0x40):
                out.append(src[child]); pos = 5
                if len(out) >= n:
                    break
            else:
                pos = child
    return bytes(out[:n])


def bitunpack(src, sw, dw, offset, zero):
    out, acc, nb = bytearray(), 0, 0
    for byte in src:
        for s in range(0, 8, sw):
            v = byte >> s & ((1 << sw) - 1)
            if v or zero:
                v = (v + offset) & ((1 << dw) - 1)
            acc |= v << nb
            nb += dw
            if nb == 32:
                out += acc.to_bytes(4, "little"); acc, nb = 0, 0
    return bytes(out)
