#!/usr/bin/env python3
"""Build the bundled Ubuntu arm64 rootfs and Android native runtime pieces.

Outputs (relative to repo root):
  android/app/src/main/assets/runtime/rootfs.pak
  android/app/src/main/jniLibs/arm64-v8a/libproot.so
  android/app/src/main/jniLibs/arm64-v8a/libtalloc.so
  android/app/src/main/jniLibs/arm64-v8a/libandroid-shmem.so
  android/app/src/main/jniLibs/arm64-v8a/libproot_loader.so

Usage:
  python3 tooling/build_rootfs.py [--cache DIR] [--skip-download]
"""
from __future__ import annotations

import argparse
import os
import shutil
import struct
import subprocess
import sys
import tarfile
import time
import urllib.request
from pathlib import Path

OPENCODE_VERSION = "1.19.6"
UBUNTU_BASE = "ubuntu-base-24.04.5-base-arm64.tar.gz"

DOWNLOADS = {
    UBUNTU_BASE: "https://mirrors.tuna.tsinghua.edu.cn/ubuntu-cdimage/ubuntu-base/releases/24.04/release/" + UBUNTU_BASE,
    "opencode-linux-arm64.tgz": "https://registry.npmmirror.com/opencode-linux-arm64/-/opencode-linux-arm64-{}.tgz".format(OPENCODE_VERSION),
    "proot.deb": "https://packages.termux.dev/apt/termux-main/pool/main/p/proot/proot_5.1.107.105_aarch64.deb",
    "libtalloc.deb": "https://packages.termux.dev/apt/termux-main/pool/main/libt/libtalloc/libtalloc_2.6.0_aarch64.deb",
    "libandroid-shmem.deb": "https://packages.termux.dev/apt/termux-main/pool/main/liba/libandroid-shmem/libandroid-shmem_0.7_aarch64.deb",
}

RESOLV_CONF = "nameserver 223.5.5.5\nnameserver 119.29.29.29\nnameserver 8.8.8.8\n"
HOSTS = "127.0.0.1 localhost\n::1 localhost ip6-localhost ip6-loopback\n"


def log(msg: str) -> None:
    print(f"[build_rootfs] {msg}", flush=True)


def download(url: str, dest: Path) -> None:
    if dest.exists() and dest.stat().st_size > 0:
        log(f"cache hit {dest.name} ({dest.stat().st_size // 1024 // 1024} MB)")
        return
    tmp = dest.with_suffix(dest.suffix + ".part")
    log(f"downloading {url}")
    start = time.time()
    with urllib.request.urlopen(url, timeout=120) as r, open(tmp, "wb") as f:
        shutil.copyfileobj(r, f, 1 << 20)
    tmp.rename(dest)
    log(f"saved {dest.name} ({dest.stat().st_size // 1024 // 1024} MB, {time.time() - start:.1f}s)")


def run(cmd: list[str], **kw) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, check=True, **kw)


def extract_deb(deb: Path, out: Path) -> None:
    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)
    if shutil.which("dpkg-deb"):
        run(["dpkg-deb", "-x", str(deb), str(out)])
        return
    raise RuntimeError("dpkg-deb is required to extract Termux packages")


def termux_path(root: Path, rel: str) -> Path:
    return root / "data/data/com.termux/files/usr" / rel


def elf_dynamic_info(d: bytes):
    e_phoff = struct.unpack_from("<Q", d, 32)[0]
    e_phentsize = struct.unpack_from("<H", d, 54)[0]
    e_phnum = struct.unpack_from("<H", d, 56)[0]
    loads, dyn = [], None
    for i in range(e_phnum):
        off = e_phoff + i * e_phentsize
        p_type, _ = struct.unpack_from("<II", d, off)
        p_offset, p_vaddr, _p, p_filesz, _m, _a = struct.unpack_from("<QQQQQQ", d, off + 8)
        if p_type == 1:
            loads.append((p_vaddr, p_offset, p_filesz))
        elif p_type == 2:
            dyn = (p_offset, p_filesz)
    return loads, dyn


def vaddr_to_offset(loads, vaddr):
    for va, off, size in loads:
        if va <= vaddr < va + size:
            return off + (vaddr - va)
    raise RuntimeError(f"cannot map vaddr {vaddr:#x}")


def elf_patch_needed(path: Path, old: str, new: str) -> bool:
    assert len(new) <= len(old)
    d = bytearray(path.read_bytes())
    if d[:4] != b"\x7fELF" or d[4] != 2:
        raise RuntimeError(f"{path} is not ELF64")
    loads, dyn = elf_dynamic_info(d)
    if dyn is None:
        raise RuntimeError(f"{path} has no PT_DYNAMIC")
    o, sz = dyn
    needed_offsets, strtab = [], None
    for j in range(0, sz, 16):
        tag, val = struct.unpack_from("<qq", d, o + j)
        if tag == 0:
            break
        if tag == 1:
            needed_offsets.append(val)
        elif tag == 5:
            strtab = val
    if strtab is None:
        raise RuntimeError(f"{path} has no DT_STRTAB")
    str_off = vaddr_to_offset(loads, strtab)
    patched = False
    for noff in needed_offsets:
        start = str_off + noff
        end = d.index(0, start)
        current = bytes(d[start:end]).decode()
        if current == old:
            replacement = new.encode() + b"\x00" * (end - start - len(new))
            d[start:end] = replacement
            patched = True
    if patched:
        path.write_bytes(bytes(d))
    return patched


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", default="/tmp/oc-rootfs-cache")
    ap.add_argument("--repo", default=str(Path(__file__).resolve().parent.parent))
    ap.add_argument("--skip-download", action="store_true")
    args = ap.parse_args()

    cache = Path(args.cache)
    cache.mkdir(parents=True, exist_ok=True)
    repo = Path(args.repo).resolve()
    assets_dir = repo / "android/app/src/main/assets/runtime"
    jni_dir = repo / "android/app/src/main/jniLibs/arm64-v8a"
    assets_dir.mkdir(parents=True, exist_ok=True)
    jni_dir.mkdir(parents=True, exist_ok=True)

    files = {}
    for name, url in DOWNLOADS.items():
        p = cache / name
        if not p.exists():
            if args.skip_download:
                raise SystemExit(f"missing cached file {p}")
            download(url, p)
        files[name] = p

    staging = cache / "rootfs"
    if staging.exists():
        log("cleaning previous rootfs staging dir")
        shutil.rmtree(staging)
    staging.mkdir(parents=True)

    log(f"extracting {UBUNTU_BASE}")
    t0 = time.time()
    with tarfile.open(files[UBUNTU_BASE], "r:gz") as tf:
        tf.extractall(staging, filter="fully_trusted")
    log(f"ubuntu base extracted in {time.time() - t0:.1f}s")

    opencode_tmp = cache / "opencode-extract"
    if opencode_tmp.exists():
        shutil.rmtree(opencode_tmp)
    opencode_tmp.mkdir()
    with tarfile.open(files["opencode-linux-arm64.tgz"], "r:gz") as tf:
        member = next((m for m in tf.getmembers() if m.name.endswith("bin/opencode")), None)
        if member is None:
            raise SystemExit("opencode binary not found in tarball")
        src = tf.extractfile(member)
        if src is None:
            raise SystemExit("cannot read opencode binary from tarball")
        bin_dir = staging / "usr/local/bin"
        bin_dir.mkdir(parents=True, exist_ok=True)
        target = bin_dir / "opencode"
        with open(target, "wb") as f:
            shutil.copyfileobj(src, f, 1 << 20)
        target.chmod(0o755)
        log(f"installed opencode {OPENCODE_VERSION} ({target.stat().st_size // 1024 // 1024} MB)")

    (staging / "root").mkdir(exist_ok=True)
    (staging / "tmp").mkdir(exist_ok=True)
    os.chmod(staging / "tmp", 0o1777)
    (staging / "dev").mkdir(exist_ok=True)
    (staging / "proc").mkdir(exist_ok=True)
    (staging / "sys").mkdir(exist_ok=True)
    (staging / "etc/ssl/certs").mkdir(parents=True, exist_ok=True)
    (staging / "root/.local/share").mkdir(parents=True, exist_ok=True)
    (staging / "root/.cache").mkdir(parents=True, exist_ok=True)

    ca_candidates = [Path("/etc/ssl/certs/ca-certificates.crt"), Path("/etc/pki/tls/certs/ca-bundle.crt")]
    ca_src = next((p for p in ca_candidates if p.exists()), None)
    if ca_src is None and not args.skip_download:
        ca_src = cache / "cacert.pem"
        download("https://curl.se/ca/cacert.pem", ca_src)
    if ca_src is not None and ca_src.exists():
        shutil.copyfile(ca_src, staging / "etc/ssl/certs/ca-certificates.crt")
        (staging / "etc/ssl/certs/ca-certificates.crt").chmod(0o644)
        log(f"installed CA bundle from {ca_src}")
    else:
        log("WARNING: no CA bundle installed; HTTPS inside container may fail")

    (staging / "etc/resolv.conf").write_text(RESOLV_CONF)
    (staging / "etc/hosts").write_text(HOSTS)

    out_tar = assets_dir / "rootfs.pak"
    for stale in ("rootfs.tar.gz", "rootfs.tar"):
        p = assets_dir / stale
        if p.exists():
            p.unlink()
    tmp_tar = out_tar.with_suffix(".pak.part")
    log("packing rootfs.tar.gz (gzip -6)")
    t0 = time.time()
    with tarfile.open(tmp_tar, "w:gz", compresslevel=6) as tf:
        tf.add(staging, arcname=".")
    tmp_tar.rename(out_tar)
    log(f"packed {out_tar} ({out_tar.stat().st_size // 1024 // 1024} MB, {time.time() - t0:.1f}s)")

    log("preparing proot + termux libs")
    proot_dir = cache / "proot-extract"
    talloc_dir = cache / "talloc-extract"
    shmem_dir = cache / "shmem-extract"
    extract_deb(files["proot.deb"], proot_dir)
    extract_deb(files["libtalloc.deb"], talloc_dir)
    extract_deb(files["libandroid-shmem.deb"], shmem_dir)

    shutil.copyfile(termux_path(proot_dir, "bin/proot"), jni_dir / "libproot.so")
    shutil.copyfile(termux_path(proot_dir, "libexec/proot/loader"), jni_dir / "libproot_loader.so")
    shutil.copyfile(termux_path(talloc_dir, "lib/libtalloc.so.2.6.0"), jni_dir / "libtalloc.so")
    shutil.copyfile(termux_path(shmem_dir, "lib/libandroid-shmem.so"), jni_dir / "libandroid-shmem.so")
    for f in jni_dir.iterdir():
        if f.is_file():
            f.chmod(0o755)

    if elf_patch_needed(jni_dir / "libproot.so", "libtalloc.so.2", "libtalloc.so"):
        log("patched libproot.so: libtalloc.so.2 -> libtalloc.so")
    else:
        log("WARNING: libtalloc.so.2 DT_NEEDED entry not found in proot")

    total = sum(f.stat().st_size for f in jni_dir.iterdir() if f.is_file())
    log(f"native libs: {', '.join(sorted(f.name for f in jni_dir.iterdir()))} ({total // 1024} KB)")
    log("done")
    return 0


if __name__ == "__main__":
    sys.exit(main())
