#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
compiler_cmd="${KOVA_BIN:-${KEELC:-kova}}"
if [[ "$compiler_cmd" == */* ]]; then
    compiler=$(cd -- "$(dirname -- "$compiler_cmd")" && pwd)/$(basename -- "$compiler_cmd")
else
    compiler=$(command -v -- "$compiler_cmd")
fi
toolchain_root=$(cd -- "$(dirname -- "$compiler")/.." && pwd)
scratch=$(mktemp -d "${TMPDIR:-/tmp}/kova-text-store.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT

mkdir "$scratch/project" "$scratch/tmp"
(
    cd -- "$repo"
    tar -cf - mod.kova x/text/doc x/text/rules x/text/store tests/store
) | tar -xf - -C "$scratch/project"

# Expose standalone x/sqlite and x/sql packages from kova-pl/data when not bundled in SDK.
has_bundled_sql=0
if [[ ( -f "$toolchain_root/x/sqlite/sqlite.kova" || -f "$toolchain_root/x/sqlite/sqlite.keel" ) &&       ( -f "$toolchain_root/x/sql/sql.kova" || -f "$toolchain_root/x/sql/sql.keel" ) ]]; then
    has_bundled_sql=1
fi
if [[ "$has_bundled_sql" -eq 0 ]]; then
    data_root="${KOVA_DATA_ROOT:-${KEEL_DATA_ROOT:-}}"
    if [[ -z "$data_root" ]]; then
        for cand in "$repo/../data" "$repo/../kova-data" "$toolchain_root/../data" "$toolchain_root/../kova-data"; do
            if [[ -d "$cand/x/sqlite" && -d "$cand/x/sql" ]]; then
                data_root="$cand"
                break
            fi
        done
    fi
    if [[ -z "$data_root" || ! -d "$data_root/x/sqlite" || ! -d "$data_root/x/sql" ]]; then
        printf '%s\n' 'Set KOVA_DATA_ROOT to a kova-pl/data checkout containing x/sqlite and x/sql.' >&2
        exit 1
    fi
    data_root=$(cd -- "$data_root" && pwd)
    cp -R "$data_root/x/sqlite" "$data_root/x/sql" "$scratch/project/x/"
    if [[ -d "$data_root/x/columnar" ]]; then
        cp -R "$data_root/x/columnar" "$scratch/project/x/"
    fi
fi

# Normalize staged x/ sources if kova-pl/data checkout still carries pre-v0.4.5 .keel syntax.
python3 - "$compiler" "$scratch/project/x" <<'PY'
import json, os, re, shutil, subprocess, sys, tempfile
from pathlib import Path

kova = sys.argv[1]
x_dir = Path(sys.argv[2])

def blank_imports(data: bytes) -> bytes:
    out = bytearray(data)
    i, n = 0, len(out)
    while i < n:
        while i < n and out[i] in (32, 9):
            i += 1
        if i + 1 < n and out[i] == 47 and out[i + 1] == 47:
            while i < n and out[i] != 10:
                i += 1
            i += 1
            continue
        if out[i:i + 6] == b"import" and i + 6 < n and out[i + 6] in (32, 9):
            d = 0
            while i < n:
                if out[i] == 123: d += 1
                elif out[i] == 125 and d > 0: d -= 1
                elif out[i] == 10 and d == 0: break
                if out[i] not in (10, 13): out[i] = 32
                i += 1
        while i < n and out[i] != 10:
            i += 1
        i += 1
    return bytes(out)

def scan_end(data: bytes, start: int) -> int:
    i, n, d = start, len(data), 0
    while i < n:
        b = data[i]
        if b in (34, 39):
            q = b; i += 1
            while i < n:
                if data[i] == 92: i += 2; continue
                if data[i] == q: i += 1; break
                i += 1
            continue
        if i + 1 < n and b == 47 and data[i + 1] == 47 and d == 0: break
        if b in (40, 91, 123): d += 1
        elif b in (41, 93, 125):
            if d == 0: break
            d -= 1
        elif d == 0 and b in (10, 13, 59, 44): break
        i += 1
    while i > start and data[i - 1] in (32, 9): i -= 1
    return i

# Convert legacy keel.mod + build.keel to mod.kova in staged x/sql and x/sqlite if needed
if (x_dir / "sql/keel.mod").is_file() and not (x_dir / "sql/mod.kova").is_file():
    (x_dir / "sql/mod.kova").write_text(
        'import std.build.{Build}\npub const mod_info = Mod {\n    name: "kova_data_sql",\n    version: "0.4.0",\n    kova: "0.4.5",\n    capabilities: [.ffi],\n}\npub fn build(mut b: Build) -> void {\n    let target = b.standard_target()\n    let sql = b.add_lib(name: "sql", root: b.path("sql.kova"), target: target)\n    sql.add_c_source_files([b.path("native/uuid.c")], ["-std=c11", "-O2"])\n}\n'
    )
    (x_dir / "sql/keel.mod").unlink(missing_ok=True)
    (x_dir / "sql/build.keel").unlink(missing_ok=True)
if (x_dir / "sqlite/keel.mod").is_file() and not (x_dir / "sqlite/mod.kova").is_file():
    (x_dir / "sqlite/mod.kova").write_text(
        'import std.build.{Build}\npub const mod_info = Mod {\n    name: "sqlite",\n    version: "0.4.0",\n    fingerprint: 0x82ce9308470c1b85,\n    kova: "0.4.5",\n    capabilities: [.ffi],\n    links_native: None,\n}\npub fn build(mut b: Build) -> void {\n    let target = b.standard_target()\n    let sqlite = b.add_lib(name: "sqlite", root: b.path("sqlite.kova"), target: target)\n    sqlite.add_c_source_files([b.path("native/rt_sqlite_dyn.c")], ["-std=gnu11", "-O2", "-ffunction-sections", "-fdata-sections", "-fvisibility=hidden"])\n}\n'
    )
    (x_dir / "sqlite/keel.mod").unlink(missing_ok=True)
    (x_dir / "sqlite/build.keel").unlink(missing_ok=True)

# Ensure every .keel in staged x/ has a .kova counterpart and upgrade retired syntax
for kp in list(x_dir.rglob("*.keel")):
    if kp.name == "build.keel":
        continue
    vp = kp.with_suffix(".kova")
    if not vp.exists():
        shutil.copy2(kp, vp)

with tempfile.TemporaryDirectory() as td:
    probe = Path(td) / "p.kova"
    for vp in sorted(x_dir.rglob("*.kova")):
        if vp.name == "mod.kova":
            continue
        data = vp.read_bytes()
        for _ in range(5):
            probe.write_bytes(blank_imports(data))
            r = subprocess.run([kova, "check", "--syntax-only", "--format=json", str(probe)], cwd=td, capture_output=True, text=True)
            if not r.stdout.strip().startswith("{"):
                break
            diags = json.loads(r.stdout).get("diagnostics", [])
            e920 = {d["offset"]: d for d in diags if d.get("code") == "E0920"}
            e921 = [d for d in diags if d.get("code") == "E0921"]
            if e920:
                buf = bytearray(data)
                for off in sorted(e920.keys(), reverse=True):
                    msg = e920[off]["message"]
                    if "`++`" in msg and buf[off:off + 2] == b"++":
                        buf[off:off + 2] = b"+"
                    elif "`::`" in msg and buf[off:off + 2] == b"::":
                        buf[off:off + 2] = b"."
                    elif "`orelse`" in msg and buf[off:off + 6] == b"orelse":
                        buf[off:off + 6] = b"??"
                    elif "`catch |error|`" in msg and buf[off:off + 5] == b"catch":
                        j = off + 5
                        while j < len(buf) and buf[j] in (32, 9, 10, 13): j += 1
                        if j < len(buf) and buf[j] == 124:
                            j += 1
                            while j < len(buf) and buf[j] in (32, 9): j += 1
                            s = j
                            while j < len(buf) and (chr(buf[j]).isalnum() or buf[j] == 95): j += 1
                            ident = bytes(buf[s:j]).decode()
                            while j < len(buf) and buf[j] != 124: j += 1
                            j += 1
                            while j < len(buf) and buf[j] in (32, 9, 10, 13): j += 1
                            if j < len(buf) and buf[j] == 123:
                                buf[off:j] = b"catch " if ident == "_" else f"catch {ident} ".encode()
                            else:
                                end = scan_end(bytes(buf), j)
                                ex = bytes(buf[j:end]).strip()
                                pre = b"catch { " if ident == "_" else f"catch {ident} {{ ".encode()
                                buf[off:end] = pre + ex + b" }"
                data = bytes(buf)
                continue
            if e921:
                rf = subprocess.run([kova, "fmt", "--stdin"], input=data, capture_output=True)
                if rf.returncode == 0 and rf.stdout != data:
                    data = rf.stdout
                    continue
            break
        if vp.name == "db_pool.kova" and b"_sql_query_cgu_anchor" not in data:
            data += b'\nfn _sql_query_cgu_anchor() -> SqlQuery { return sql"SELECT 1" }\n'
        vp.write_bytes(data)
        shutil.copy2(vp, vp.with_suffix(".keel"))
PY

# Stage .keel module aliases in temporary scratch until Stage-1 loader resolves .kova imports directly.
while IFS= read -r -d '' src; do
    compat="${src%.kova}.keel"
    [[ -e "$compat" ]] || cp "$src" "$compat"
done < <(find "$scratch/project" -type f -name '*.kova' ! -name 'mod.kova' -print0)

export TMPDIR="$scratch/tmp"
export KOVA_CACHE_DIR="$scratch/cache"
export KEEL_CACHE_DIR="$scratch/cache"
export KEEL_CGU_COUNT=1

kova_libc_flags=()
if [[ $(uname -s) == Linux ]]; then
    kova_libc_flags+=(--libc=gnu)
fi

cd -- "$scratch/project"
"$compiler" test "${kova_libc_flags[@]}" tests/store/persistence_test.kova
"$compiler" test "${kova_libc_flags[@]}" tests/store/search_test.kova
"$compiler" test "${kova_libc_flags[@]}" tests/store/backup_test.kova
"$compiler" run "${kova_libc_flags[@]}" tests/store/smoke.kova
