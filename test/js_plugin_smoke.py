"""Test the selected runtime through the C API console, without user data."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile


def run(console, library, javascript):
    with tempfile.TemporaryDirectory(prefix="rime-js-smoke-") as directory:
        root = Path(directory)
        (root / "default.yaml").write_text(
            'config_version: "1"\nschema_list:\n  - schema: smoke\n',
            encoding="utf-8",
        )
        translator = "js_translator@smoke" if javascript else "table_translator"
        (root / "smoke.schema.yaml").write_text(
            f"""schema:
  schema_id: smoke
  name: Smoke
  version: "1"
speller:
  alphabet: abc
engine:
  processors: [speller, selector, navigator, express_editor]
  segmentors: [abc_segmentor, fallback_segmentor]
  translators: [{translator}]
  filters: [uniquifier]
translator:
  dictionary: smoke
  enable_user_dict: false
""",
            encoding="utf-8",
        )
        if javascript:
            (root / "js").mkdir()
            (root / "js/smoke.js").write_text(
                'export function create() { return { *translate(input) { '
                'if (input === "abc") yield { text: "js-smoke" }; } }; }\n',
                encoding="utf-8",
            )
        else:
            # Use a realistic dictionary size here. A one-entry dictionary can
            # trigger a known mapped-table growth issue independently of JS.
            entries = "".join(
                f"fixture-{i:03d}\t{'a' * (4 + i // 32)}{'b' * (1 + i % 32)}\n"
                for i in range(128)
            )
            (root / "smoke.dict.yaml").write_text(
                '---\nname: smoke\nversion: "1"\nsort: original\n...\nnative-smoke\tabc\n'
                + entries,
                encoding="utf-8",
            )
        env = os.environ.copy()
        for var in ("PATH", "LD_LIBRARY_PATH", "DYLD_LIBRARY_PATH"):
            env[var] = str(library) + os.pathsep + env.get(var, "")
        env.update(HOME=str(root), XDG_CONFIG_HOME=str(root), XDG_DATA_HOME=str(root),
                   RIME_JS_TIMEOUT_MS="1000", RIME_JS_MEMORY_MB="64")
        result = subprocess.run([str(console)], cwd=root, env=env,
                                input="abc\n{space}\nexit\n", text=True,
                                encoding="utf-8", errors="replace",
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                timeout=60)
        expected = "commit: " + ("js-smoke" if javascript else "native-smoke")
        if result.returncode or expected not in result.stdout:
            raise RuntimeError(f"Expected {expected!r}: exit {result.returncode}\n"
                               f"{result.stdout}\n{result.stderr}")
        print(expected)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("console", type=Path)
    parser.add_argument("library_dir", type=Path)
    parser.add_argument("--native-only", action="store_true")
    args = parser.parse_args()
    run(args.console.resolve(), args.library_dir.resolve(), False)
    if not args.native_only:
        run(args.console.resolve(), args.library_dir.resolve(), True)
