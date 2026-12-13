# make-delta-byte-array.py -- write delta-byte-array.parquet, a Parquet file
# whose texts are written by their shared starts (DELTA_BYTE_ARRAY).
#
# @copyright 2026 Jon Ruttan
# @license MIT No Attribution (MIT-0)
#
# Usage: python3 tests/fixtures/make-delta-byte-array.py
#
# DuckDB reads this encoding but does not write it, so the file is written
# here, with nothing but the standard library: its pages, uncompressed and
# of the first kind, and its footer in Thrift's compact protocol.  DuckDB
# is the oracle for what the file holds.
#
# What is in it:
#   n     INT32, 0 to 299, plain
#   url   texts sharing a long start, in two pages of 150, so the second
#         page starts again from no text before it
#   tag   texts that may be NULL, some sharing nothing with the one before,
#         one the empty text, in one page

import os
import struct

ROWS = 300
PAGE = 150


def urls(lo, hi):
    return ['https://example.org/items/%05d' % x for x in range(lo, hi)]


def tag(x):
    if x % 7 == 0:
        return None
    if x % 25 == 0:
        return ''
    if x % 10 == 3:
        return 'other-%d' % x
    return 'tag-%d' % (x // 10)


# --- encodings -------------------------------------------------------------

def varint(n):
    out = bytearray()
    while True:
        b = n & 0x7f
        n >>= 7
        if n:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


def zigzag(n):
    return (n << 1) ^ (n >> 63)


def packed(values, width):
    bits = 0
    nbits = 0
    out = bytearray()
    for v in values:
        bits |= v << nbits
        nbits += width
        while nbits >= 8:
            out.append(bits & 0xff)
            bits >>= 8
            nbits -= 8
    if nbits:
        out.append(bits & 0xff)
    return bytes(out)


BLOCK = 128
MINIBLOCKS = 4
PER = BLOCK // MINIBLOCKS


def delta_binary_packed(values):
    out = bytearray(varint(BLOCK) + varint(MINIBLOCKS) + varint(len(values))
                    + varint(zigzag(values[0] if values else 0)))
    deltas = [b - a for a, b in zip(values, values[1:])]
    for start in range(0, len(deltas), BLOCK):
        block = deltas[start:start + BLOCK]
        least = min(block)
        out += varint(zigzag(least))
        minis = [block[i:i + PER] for i in range(0, BLOCK, PER)]
        widths = [max((d - least for d in m), default=0).bit_length() for m in minis]
        out += bytes(widths)
        for m, w in zip(minis, widths):
            if not m:
                continue
            out += packed([d - least for d in m] + [0] * (PER - len(m)), w)
    return bytes(out)


def delta_length_byte_array(texts):
    return delta_binary_packed([len(t) for t in texts]) + b''.join(texts)


def delta_byte_array(texts):
    prefixes, suffixes, last = [], [], b''
    for t in texts:
        p = 0
        while p < len(t) and p < len(last) and t[p] == last[p]:
            p += 1
        prefixes.append(p)
        suffixes.append(t[p:])
        last = t
    return delta_binary_packed(prefixes) + delta_length_byte_array(suffixes)


def levels(present):
    # runs of one level each, the hybrid's RLE form at a width of one bit
    out = bytearray()
    i = 0
    while i < len(present):
        j = i
        while j < len(present) and present[j] == present[i]:
            j += 1
        out += varint((j - i) << 1) + bytes([1 if present[i] else 0])
        i = j
    return struct.pack('<I', len(out)) + bytes(out)


# --- Thrift's compact protocol ---------------------------------------------

I32, I64, BINARY, LIST, STRUCT = 5, 6, 8, 9, 12


def struct_(*fields):
    out = bytearray()
    last = 0
    for fid, kind, value in fields:
        delta = fid - last
        assert 0 < delta < 16
        out.append((delta << 4) | kind)
        out += encode(kind, value)
        last = fid
    out.append(0)
    return bytes(out)


def encode(kind, value):
    if kind in (I32, I64):
        return varint(zigzag(value))
    if kind == BINARY:
        b = value.encode() if isinstance(value, str) else value
        return varint(len(b)) + b
    if kind == STRUCT:
        return value
    if kind == LIST:
        elem, items = value
        head = bytes([(len(items) << 4) | elem]) if len(items) < 15 \
            else bytes([0xf0 | elem]) + varint(len(items))
        return head + b''.join(encode(elem, v) for v in items)
    raise ValueError(kind)


PLAIN, RLE, DELTA_BYTE_ARRAY = 0, 3, 7
INT32, BYTE_ARRAY = 1, 6
REQUIRED, OPTIONAL = 0, 1
UTF8 = 0


def page(body, count, encoding):
    header = struct_((1, I32, 0), (2, I32, len(body)), (3, I32, len(body)),
                     (5, STRUCT, struct_((1, I32, count), (2, I32, encoding),
                                         (3, I32, RLE), (4, I32, RLE))))
    return header + body


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    out = bytearray(b'PAR1')
    chunks = []

    def chunk(name, physical, pages, encoding):
        start = len(out)
        for p in pages:
            out.extend(p)
        size = len(out) - start
        chunks.append(struct_(
            (2, I64, start),
            (3, STRUCT, struct_((1, I32, physical),
                                (2, LIST, (I32, [encoding, RLE])),
                                (3, LIST, (BINARY, [name])),
                                (4, I32, 0),
                                (5, I64, ROWS),
                                (6, I64, size),
                                (7, I64, size),
                                (9, I64, start)))))

    chunk('n', INT32,
          [page(b''.join(struct.pack('<i', x) for x in range(ROWS)), ROWS, PLAIN)], PLAIN)
    chunk('url', BYTE_ARRAY,
          [page(delta_byte_array([u.encode() for u in urls(lo, lo + PAGE)]), PAGE,
                DELTA_BYTE_ARRAY)
           for lo in range(0, ROWS, PAGE)], DELTA_BYTE_ARRAY)
    tags = [tag(x) for x in range(ROWS)]
    chunk('tag', BYTE_ARRAY,
          [page(levels([t is not None for t in tags])
                + delta_byte_array([t.encode() for t in tags if t is not None]),
                ROWS, DELTA_BYTE_ARRAY)], DELTA_BYTE_ARRAY)

    schema = [
        struct_((4, BINARY, 'schema'), (5, I32, 3)),
        struct_((1, I32, INT32), (3, I32, REQUIRED), (4, BINARY, 'n')),
        struct_((1, I32, BYTE_ARRAY), (3, I32, REQUIRED), (4, BINARY, 'url'),
                (6, I32, UTF8), (10, STRUCT, struct_((1, STRUCT, struct_())))),
        struct_((1, I32, BYTE_ARRAY), (3, I32, OPTIONAL), (4, BINARY, 'tag'),
                (6, I32, UTF8), (10, STRUCT, struct_((1, STRUCT, struct_())))),
    ]
    row_group = struct_((1, LIST, (STRUCT, chunks)), (2, I64, len(out) - 4), (3, I64, ROWS))
    footer = struct_((1, I32, 1), (2, LIST, (STRUCT, schema)), (3, I64, ROWS),
                     (4, LIST, (STRUCT, [row_group])),
                     (6, BINARY, 'make-delta-byte-array.py'))
    out += footer + struct.pack('<I', len(footer)) + b'PAR1'
    with open(os.path.join(here, 'delta-byte-array.parquet'), 'wb') as f:
        f.write(out)


main()
