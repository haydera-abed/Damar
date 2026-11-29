#!/usr/bin/env python3
"""توقيع ملف APK بمخطط التوقيع v2 من أندرويد (APK Signature Scheme v2).

تنفيذ صغير ومستقل لمواصفات أندرويد الموثّقة:
https://source.android.com/docs/security/features/apksigning/v2
لا يحتاج إلا Python 3 وأداة openssl للتوقيع بمفتاح RSA (خوارزمية 0x0103: RSA PKCS#1 v1.5 + SHA-256).

الاستخدام:
    python3 apk_sign_v2.py unsigned.apk signed.apk key.pem cert.der
    python3 apk_sign_v2.py --verify signed.apk

key.pem: المفتاح الخاص (PEM)، cert.der: الشهادة (X.509 DER). مثال لإنشائهما:
    keytool -genkeypair -keystore k.p12 -storetype PKCS12 -alias app -keyalg RSA -keysize 2048 -validity 10000
    openssl pkcs12 -in k.p12 -nodes -nocerts -out key.pem
    openssl pkcs12 -in k.p12 -nokeys -clcerts | openssl x509 -outform DER -out cert.der
"""
import hashlib
import os
import struct
import subprocess
import sys
import tempfile

ALG_RSA_PKCS1_SHA256 = 0x0103
V2_BLOCK_ID = 0x7109871A
MAGIC = b"APK Sig Block 42"
CHUNK = 1024 * 1024


def lp(b: bytes) -> bytes:
    """بيانات مسبوقة بطولها (uint32 little-endian)."""
    return struct.pack("<I", len(b)) + b


def find_eocd(data: bytes) -> int:
    # سجل نهاية الدليل المركزي: 22 بايت + تعليق حتى 65535
    for i in range(len(data) - 22, max(-1, len(data) - 22 - 65536), -1):
        if data[i:i + 4] == b"PK\x05\x06":
            comment_len = struct.unpack_from("<H", data, i + 20)[0]
            if i + 22 + comment_len == len(data):
                return i
    raise ValueError("EOCD not found: not a zip/apk")


def split(data: bytes):
    eocd = find_eocd(data)
    cd_off = struct.unpack_from("<I", data, eocd + 16)[0]
    cd_size = struct.unpack_from("<I", data, eocd + 12)[0]
    if cd_off + cd_size != eocd:
        raise ValueError("unexpected data between central directory and EOCD")
    return cd_off, eocd


def chunked_digest(sections) -> bytes:
    digests = []
    for s in sections:
        for i in range(0, len(s), CHUNK):
            c = s[i:i + CHUNK]
            digests.append(hashlib.sha256(b"\xa5" + struct.pack("<I", len(c)) + c).digest())
    return hashlib.sha256(b"\x5a" + struct.pack("<I", len(digests)) + b"".join(digests)).digest()


def openssl(args, inp: bytes) -> bytes:
    return subprocess.run(["openssl"] + args, input=inp, check=True, capture_output=True).stdout


def has_signing_block(data: bytes, cd_off: int) -> bool:
    return cd_off >= 32 and data[cd_off - 16:cd_off] == MAGIC


def sign(src: str, dst: str, key_pem: str, cert_der: str) -> None:
    data = open(src, "rb").read()
    cd_off, eocd = split(data)
    if has_signing_block(data, cd_off):
        raise ValueError("APK already has a signing block; sign the unsigned export")
    entries, cd, eocd_rec = data[:cd_off], data[cd_off:eocd], data[eocd:]
    digest = chunked_digest([entries, cd, eocd_rec])
    cert = open(cert_der, "rb").read()
    pubkey = openssl(["x509", "-inform", "DER", "-pubkey", "-noout"], cert)
    pubkey_der = openssl(["pkey", "-pubin", "-outform", "DER"], pubkey)

    signed_data = (
        lp(lp(struct.pack("<I", ALG_RSA_PKCS1_SHA256) + lp(digest)))   # digests
        + lp(lp(cert))                                                  # certificates
        + lp(b"")                                                       # additional attributes
    )
    with tempfile.NamedTemporaryFile() as f:
        f.write(signed_data)
        f.flush()
        signature = subprocess.run(["openssl", "dgst", "-sha256", "-sign", key_pem, f.name],
                                   check=True, capture_output=True).stdout
    signer = lp(signed_data) + lp(lp(struct.pack("<I", ALG_RSA_PKCS1_SHA256) + lp(signature))) + lp(pubkey_der)
    v2_value = lp(lp(signer))

    pair = struct.pack("<Q", 4 + len(v2_value)) + struct.pack("<I", V2_BLOCK_ID) + v2_value
    block_size = len(pair) + 8 + 16          # الحجم لا يشمل حقل الحجم الأول
    block = struct.pack("<Q", block_size) + pair + struct.pack("<Q", block_size) + MAGIC

    new_eocd = bytearray(eocd_rec)
    struct.pack_into("<I", new_eocd, 16, cd_off + len(block))
    with open(dst, "wb") as out:
        out.write(entries + block + cd + bytes(new_eocd))


def verify(path: str) -> None:
    data = open(path, "rb").read()
    cd_off, eocd = split(data)
    if not has_signing_block(data, cd_off):
        raise ValueError("no APK signing block")
    size = struct.unpack_from("<Q", data, cd_off - 24)[0]
    start = cd_off - size - 8
    if struct.unpack_from("<Q", data, start)[0] != size:
        raise ValueError("signing block size mismatch")
    pos, end, v2 = start + 8, cd_off - 24, None
    while pos < end:
        ln = struct.unpack_from("<Q", data, pos)[0]
        bid = struct.unpack_from("<I", data, pos + 8)[0]
        if bid == V2_BLOCK_ID:
            v2 = data[pos + 12:pos + 8 + ln]
        pos += 8 + ln
    if v2 is None:
        raise ValueError("no v2 signature")

    def rd(b, o):
        n = struct.unpack_from("<I", b, o)[0]
        return b[o + 4:o + 4 + n], o + 4 + n

    signers, _ = rd(v2, 0)
    signer, _ = rd(signers, 0)
    signed_data, o = rd(signer, 0)
    sigs, o = rd(signer, o)
    pubkey_der, o = rd(signer, o)
    sig_rec, _ = rd(sigs, 0)
    alg = struct.unpack_from("<I", sig_rec, 0)[0]
    signature, _ = rd(sig_rec, 4)
    assert alg == ALG_RSA_PKCS1_SHA256, "unsupported algorithm"
    with tempfile.TemporaryDirectory() as d:
        open(os.path.join(d, "pub.der"), "wb").write(pubkey_der)
        open(os.path.join(d, "sig"), "wb").write(signature)
        open(os.path.join(d, "data"), "wb").write(signed_data)
        subprocess.run(["openssl", "dgst", "-sha256", "-keyform", "DER", "-verify", os.path.join(d, "pub.der"),
                        "-signature", os.path.join(d, "sig"), os.path.join(d, "data")], check=True, capture_output=True)
    digests, _ = rd(signed_data, 0)
    drec, _ = rd(digests, 0)
    stored, _ = rd(drec, 4)
    eocd_rec = bytearray(data[eocd:])
    struct.pack_into("<I", eocd_rec, 16, start)   # حسب المواصفات: إزاحة الدليل = بداية كتلة التوقيع
    actual = chunked_digest([data[:start], data[cd_off:eocd], bytes(eocd_rec)])
    if actual != stored:
        raise ValueError("content digest mismatch")
    print("OK: v2 signature valid, digest matches")


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--verify":
        verify(sys.argv[2])
    elif len(sys.argv) == 5:
        sign(*sys.argv[1:])
        verify(sys.argv[2])
    else:
        print(__doc__)
        sys.exit(1)
