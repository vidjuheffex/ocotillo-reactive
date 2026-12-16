"""Bundle the portable Scheme libraries for the GitHub release."""

import tarfile
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCHEME = ROOT / "src/ocotillo_reactive/scheme"


def main():
    """Pack the public source tree, license and standalone instructions."""
    version = tomllib.loads((ROOT / "pyproject.toml").read_text())["project"]["version"]
    prefix = f"ocotillo-reactive-{version}"
    target = ROOT / "dist/ocotillo-reactive-scheme.tar.gz"
    target.parent.mkdir(exist_ok=True)
    with tarfile.open(target, "w:gz") as archive:
        for path in sorted(SCHEME.rglob("*.sld")):
            archive.add(path, f"{prefix}/{path.relative_to(SCHEME)}")
        archive.add(ROOT / "LICENSE", f"{prefix}/LICENSE")
        archive.add(ROOT / "docs/standalone.md", f"{prefix}/README.md")
    print(target)


if __name__ == "__main__":
    main()
