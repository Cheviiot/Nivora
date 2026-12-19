#!/bin/bash
set -euo pipefail

package_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 - "${package_dir}/patch-documents-dir.py" <<'PY'
import hashlib
import json
from pathlib import Path
import runpy
import struct
import sys
import tempfile

patcher = runpy.run_path(sys.argv[1])
for resolver in (b"(0,i.crQ)(e).default", b"i.RX(e).default"):
    original = (
        b'let store="settings-store",key="projectlessWorkspaceRoot";'
        b"class Settings{getEffective(e){return this.get(e)??" + resolver + b"}}"
    )
    entry = {
        "offset": "0", "size": len(original),
        "integrity": {"algorithm": "SHA256", "blockSize": 64},
    }
    suffix = b"unchanged"
    directory = {"files": {
        ".vite": {"files": {"build": {"files": {"early-bootstrap-1.js": entry}}}},
        "suffix": {"offset": str(len(original)), "size": len(suffix)},
    }}
    header = json.dumps(directory).encode()
    padded = (len(header) + 3) & ~3
    data = (struct.pack("<IIII", 4, padded + 8, padded + 4, len(header))
            + (header + bytes(padded - len(header))) + original + suffix)
    with tempfile.TemporaryDirectory() as temporary:
        path = Path(temporary) / "app.asar"
        path.write_bytes(data)
        patcher["patch_archive"](path)
        archive = path.read_bytes()
        _, size, _, length = struct.unpack_from("<IIII", archive)
        files = json.loads(archive[16:16 + length])["files"]
        entry = files[".vite"]["files"]["build"]["files"]["early-bootstrap-1.js"]
        body = archive[8 + size:8 + size + entry["size"]]
        assert b'"linux"===process.platform&&"projectlessWorkspaceRoot"===e' in body
        assert resolver in body
        assert entry["integrity"]["hash"] == hashlib.sha256(body).hexdigest()
        offset = 8 + size + int(files["suffix"]["offset"])
        assert archive[offset:] == suffix
PY
echo 'OK: ChatGPT patches both desktop settings resolver formats'
