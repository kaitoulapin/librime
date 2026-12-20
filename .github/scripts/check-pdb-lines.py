"""Check representative rime compilation units in the shipped MSVC PDB."""

from pathlib import Path
import struct
import sys


def read_msf_stream(pdb, index):
    if not pdb.startswith(b"Microsoft C/C++ MSF 7.00"):
        raise ValueError("expected an MSF 7.0 PDB")
    page_size, _, _, dir_size, _, block_map = struct.unpack_from("<6I", pdb, 32)

    def pages(numbers):
        return b"".join(pdb[n * page_size:(n + 1) * page_size] for n in numbers)

    count = (dir_size + page_size - 1) // page_size
    directory = pages(struct.unpack_from(f"<{count}I", pdb, block_map * page_size))
    streams = struct.unpack_from("<I", directory)[0]
    sizes = struct.unpack_from(f"<{streams}I", directory, 4)
    offset = 4 + 4 * streams
    for i, size in enumerate(sizes):
        count = 0 if size == 0xFFFFFFFF else (size + page_size - 1) // page_size
        if i == index:
            return pages(struct.unpack_from(f"<{count}I", directory, offset))[:size]
        offset += count * 4
    raise ValueError(f"missing PDB stream {index}")


def modules_with_lines(pdb):
    # DBI stream and ModuleInfoHeader layouts:
    # https://llvm.org/docs/PDB/DbiStream.html
    dbi = read_msf_stream(pdb, 3)
    end = 64 + struct.unpack_from("<I", dbi, 24)[0]
    offset = 64
    modules = set()
    while offset < end:
        stream, symbols, c11, c13 = struct.unpack_from("<HIII", dbi, offset + 34)
        name_end = dbi.index(b"\0", offset + 64, end)
        object_end = dbi.index(b"\0", name_end + 1, end)
        name = dbi[offset + 64:name_end].decode(errors="replace")
        obj = dbi[name_end + 1:object_end].decode(errors="replace")
        offset = (object_end + 4) & ~3
        if stream == 0xFFFF or not (c11 or c13):
            continue

        # Check for a nonempty CodeView Lines subsection, not merely a
        # module entry or a file-checksum/inlinee-only subsection.
        debug = read_msf_stream(pdb, stream)
        cursor = symbols + c11
        limit = cursor + c13
        while cursor < limit:
            kind, size = struct.unpack_from("<II", debug, cursor)
            payload = cursor + 8
            cursor = payload + ((size + 3) & ~3)
            if kind == 0xF2 and size >= 32 and struct.unpack_from("<I", debug, payload + 16)[0]:
                modules.update(s.replace("\\", "/").lower() for s in (name, obj))
                break
    return modules


def main():
    pdb = Path(sys.argv[1]).read_bytes()
    required = [
        "/src/rime/engine.cc.obj",
        "/src/rime/gear/opencc.cc.obj",
        "/src/rime_api.cc.obj",
    ]
    if "--require-plugins" in sys.argv[2:]:
        required += [
            "/plugins/lua/src/modules.cc.obj",
            "/plugins/lua/thirdparty/lua5.4/lapi.c.obj",
            "/plugins/octagram/src/grammar_module.cc.obj",
            "/plugins/predict/src/predict_module.cc.obj",
        ]
    modules = modules_with_lines(pdb)
    missing = [p for p in required if not any(m.endswith(p) for m in modules)]
    if missing:
        raise SystemExit("PDB has no source lines for: " + ", ".join(missing))
    print(f"Published PDB contains source lines in all {len(required)} checked modules.")


if __name__ == "__main__":
    main()
