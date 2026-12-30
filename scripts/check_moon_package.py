"""Check exactly what moon package ships, then run the documented example."""
import json
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile

import check_docs

root = Path(__file__).resolve().parents[1]


def run(*args, cwd=root):
    return subprocess.check_output(args, cwd=cwd, encoding="utf-8")


def main():
    run("moon", "package", "--frozen")
    manifest = (root / "moon.mod").read_text(encoding="utf-8")
    version = re.search(r'^version = "([^"]+)"', manifest, re.M)[1]
    package = root / "_build" / "publish" / f"castiel-io-tethys-{version}.zip"
    tracked = check_docs.tracked_files()
    expected = {"moon.mod", "LICENSE", "README.md", "README.mbt.md"}
    expected.update(path for path in tracked
                    if re.fullmatch(r"[a-z]+/(moon\.pkg|[a-z0-9_]+\.mbt)", path)
                    and not path.startswith("bulk/")
                    and not path.endswith(("_wbtest.mbt", "_test.mbt")))
    with tempfile.TemporaryDirectory(dir=root / "_build") as tmp:
        workspace = Path(tmp)
        library = workspace / "library"
        with zipfile.ZipFile(package) as archive:
            if sorted(archive.namelist()) != sorted(expected):
                raise ValueError("Unexpected library archive contents")
            for path in expected:
                data = archive.read(path)
                if data != (root / path).read_bytes():
                    raise ValueError(f"Archive mismatch for {path}")
                dest = library / path
                dest.parent.mkdir(exist_ok=True, parents=True)
                dest.write_bytes(data)

        # A module with no root package needs README.md for its registry page.
        run("moon", "doc", "--frozen", cwd=library)
        resource = library / "_build/doc/castiel-io/tethys/resource.json"
        page = json.loads(resource.read_text(encoding="utf-8"))["readme_content"]
        if not page or f"moon add castiel-io/tethys@{version}" not in page:
            raise ValueError("Missing registry README or installation example")

        check_docs.check(tracked, page.replace("\r\n", "\n"))
        consumers = root / "browser/platform/test/consumers"
        for name in ("README.md", "README.zh-CN.md", "README.mbt.md", "browser/platform/test/consumers/moon/moon.mod"):
            if f"castiel-io/tethys@{version}" not in (root / name).read_text(encoding="utf-8"):
                raise ValueError(f"Stale module version in {name}")
        notes = (consumers / "README.md").read_text(encoding="utf-8")
        ci = (root / ".github/workflows/tests.yml").read_text(encoding="utf-8")
        compiler = re.search(r"Prepare MoonBit ([^\s]+)", ci)[1]
        if notes.count("MoonBit " + compiler) != 2 or f"mooncakes {version}" not in notes.lower():
            raise ValueError("Update both sets of consumer instructions to the tested versions")

        (workspace / "moon.work").write_text('members = ["library", "example"]\n', encoding="utf-8")
        example = workspace / "example"
        example.mkdir()
        (example / "moon.mod").write_text(
            f'name = "local/example"\nimport {{ "castiel-io/tethys@{version}", }}\n', encoding="utf-8")
        guide = (library / "README.mbt.md").read_text(encoding="utf-8")
        imports, program = re.findall(r"```moonbit\n(.+?)```", guide, re.S)
        (example / "moon.pkg").write_text(imports + 'pkgtype(kind: "executable")\n', encoding="utf-8")
        (example / "main.mbt").write_text(program, encoding="utf-8")
        for target in ("js", "wasm-gc"):
            speed = float(run("moon", "run", ".", "--target", target, "--frozen", cwd=example))
            if not abs(speed - 1506.4023297405358) < 1e-9:
                raise ValueError(f"Unexpected sound speed for {target}")
            print(target, speed, "m/s")
    print(len(expected), "files verified in", package.name)


if __name__ == "__main__":
    main()
