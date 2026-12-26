"""Package an Xcode device build and verify both bundled ARM64 executables."""
import hashlib
import os
import plistlib
import struct
import zipfile
from pathlib import Path


def check_executable(name, data):
    # 64-bit little-endian Mach-O, CPU_TYPE_ARM64, MH_EXECUTE.
    magic, cpu, _, kind, count, size = struct.unpack_from("<6I", data)
    if (magic, cpu, kind) != (0xFEEDFACF, 0x0100000C, 2):
        raise ValueError(f"{name} is not an ARM64 Mach-O executable")
    offset = 32
    for _ in range(count):
        command, length = struct.unpack_from("<II", data, offset)
        if length < 8 or offset + length > min(len(data), 32 + size):
            raise ValueError(f"{name}: malformed Mach-O load command")
        if command == 0x32:  # LC_BUILD_VERSION
            platform, minimum = struct.unpack_from("<II", data, offset + 8)
            if platform != 2 or minimum >> 16 != 26:  # PLATFORM_IOS, not IOSSIMULATOR
                raise ValueError(f"{name}: platform {platform}, deployment target {minimum >> 16}")
            print(f"{name} verified for iPhone ARM64, minimum iOS {minimum >> 16}")
            return
        offset += length
    raise ValueError(f"{name}: missing build version")


def package(root):
    products = root / "DerivedData/Build/Products"
    app = products / "Release-iphoneos/VolvoMonitor.app"
    if not app.is_dir():
        raise FileNotFoundError(f"{app} unavailable. Products: {list(products.glob('*/*.app'))}")
    target = root / "VolvoMonitor-1.7.3-unsigned.ipa"
    prefix = "Payload/VolvoMonitor.app/"
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as archive:
        for path in sorted(app.rglob("*")):
            if path.is_file():
                archive.write(path, prefix + path.relative_to(app).as_posix())
    with zipfile.ZipFile(target) as archive:
        damaged = archive.testzip()
        if damaged:
            raise ValueError(f"Bad CRC for {damaged}")
        ids = []
        for bundle in (prefix, prefix + "PlugIns/MonitorWidgets.appex/"):
            info = plistlib.loads(archive.read(bundle + "Info.plist"))
            if (info["CFBundleShortVersionString"], info["CFBundleVersion"]) != ("1.7.3", "11"):
                raise ValueError(f"{bundle} version mismatch")
            ids.append(info["CFBundleIdentifier"])
            binary = bundle + info["CFBundleExecutable"]
            if not (archive.getinfo(binary).external_attr >> 16) & 0o111:
                raise ValueError(f"{binary} lost executable permission")
            check_executable(binary, archive.read(binary))
        if ids[1] != ids[0] + ".widgets":
            raise ValueError(f"Unexpected bundle identifiers: {ids}")
    digest = hashlib.sha256(target.read_bytes()).hexdigest()
    print(f"::notice::Verified app and widget in {target.name} ({target.stat().st_size} bytes), SHA-256 {digest}")
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as summary:
        print(f"iOS 26 · ARM64 · SHA-256 `{digest}`", file=summary)


if __name__ == "__main__":
    package(Path(os.environ["RUNNER_TEMP"]))
