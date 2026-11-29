"""Checks an .ipa the way SideStore will read it: python3 scripts/check-ipa.py xtool/Lyrenne.ipa

Run by .github/workflows/ipa.yml after packaging. The zip part follows SideSign's own reader
(Sources/Archiver/Archive.swift in SideStore/SideSign): end of central directory, each entry's
local header, stored or deflate only, sizes and CRCs. Then the app inside: one Payload/*.app with
an Info.plist naming an executable that is there and carries a code signature.
"""
import plistlib, struct, sys, zlib

path = sys.argv[1]
data = open(path, "rb").read()
problems = []

# End of central directory: searched backwards from the end, as SideSign does
tail = data[max(0, len(data) - 65558):]
eocd = next((i for i in range(len(tail) - 22, -1, -1) if struct.unpack_from("<I", tail, i)[0] == 0x06054B50), None)
if eocd is None:
    sys.exit(f"{path}: no end of central directory")
total, = struct.unpack_from("<H", tail, eocd + 10)
cd_size, cd_offset = struct.unpack_from("<II", tail, eocd + 12)
if cd_offset + cd_size > len(data):
    sys.exit(f"{path}: central directory runs past the end of the file")

files = {}
cd, at = data[cd_offset:cd_offset + cd_size], 0
for _ in range(total):
    if struct.unpack_from("<I", cd, at)[0] != 0x02014B50:
        problems.append("central directory entry without its signature")
        break
    method, = struct.unpack_from("<H", cd, at + 10)
    crc, packed, size = struct.unpack_from("<III", cd, at + 16)
    name_len, extra_len, comment_len = struct.unpack_from("<HHH", cd, at + 28)
    local, = struct.unpack_from("<I", cd, at + 42)
    name = cd[at + 46:at + 46 + name_len].decode("utf-8")
    at += 46 + name_len + extra_len + comment_len
    if name.endswith("/") or size == 0:
        continue
    if struct.unpack_from("<I", data, local)[0] != 0x04034B50:
        problems.append(f"{name}: no local header where the directory says")
        continue
    local_name, local_extra = struct.unpack_from("<HH", data, local + 26)
    raw = data[local + 30 + local_name + local_extra:][:packed]
    if method == 0:
        body = raw
    elif method == 8:
        body = zlib.decompress(raw, -15)
    else:
        problems.append(f"{name}: compression method {method}, SideStore reads only stored and deflate")
        continue
    if len(body) != size or (crc and zlib.crc32(body) != crc):
        problems.append(f"{name}: size or CRC does not match")
        continue
    files[name] = body

apps = {n.split("/")[1] for n in files if n.startswith("Payload/") and n.split("/")[1].endswith(".app")}
if len(apps) != 1:
    problems.append(f"expected one app in Payload/, found {sorted(apps)}")
else:
    app = "Payload/" + apps.pop() + "/"
    info = plistlib.loads(files.get(app + "Info.plist", b"")) if app + "Info.plist" in files else {}
    exe = files.get(app + info.get("CFBundleExecutable", "?"))
    for key in ("CFBundleIdentifier", "CFBundleExecutable", "CFBundleShortVersionString", "MinimumOSVersion"):
        if key not in info:
            problems.append(f"Info.plist has no {key}")
    if exe is None:
        problems.append("the executable Info.plist names is not in the app")
    else:
        magic, = struct.unpack_from("<I", exe, 0)
        ncmds, = struct.unpack_from("<I", exe, 16)
        commands, at = set(), 32
        for _ in range(ncmds):
            cmd, size = struct.unpack_from("<II", exe, at)
            commands.add(cmd)
            at += size
        if magic != 0xFEEDFACF:
            problems.append(f"executable is not a 64-bit Mach-O (magic {magic:#x})")
        if 0x1D not in commands:
            problems.append("executable has no code signature")
        if app + "_CodeSignature/CodeResources" not in files:
            problems.append("app has no _CodeSignature/CodeResources")
    print(f"{path}: {len(files)} files, {info.get('CFBundleIdentifier')} {info.get('CFBundleShortVersionString')}")

if problems:
    sys.exit("\n".join(problems))
print("reads the way SideStore reads it, signed")
