"""Strip the Flutter Swift Package Manager integration from Runner.xcodeproj.

The agent sandbox forbids nested sandbox_exec, which SwiftPM needs to evaluate
package manifests, so xcodebuild cannot resolve packages here. The project now
has a CocoaPods setup (Podfile/Pods), so removing the SPM references returns the
project to the pod-based dependency manager and makes in-sandbox builds work.

Usage: /usr/local/bin/python3 tool/strip_spm_integration.py <path/to/project.pbxproj>
"""
from __future__ import annotations

import shutil
import sys
from pathlib import Path

IDENTIFIERS = (
    "78A318202AECB46A00862997",
    "78E0A7A72DC9AD7400C4905E",
    "78A3181F2AECB46A00862997",
    "781AD8BC2B33823900A9FFBB",
)

SECTION_MARKERS = (
    "/* Begin XCLocalSwiftPackageReference section */",
    "/* End XCLocalSwiftPackageReference section */",
    "/* Begin XCSwiftPackageProductDependency section */",
    "/* End XCSwiftPackageProductDependency section */",
)


def main(path: Path) -> None:
    backup = path.with_suffix(".pbxproj.bak-course")
    if not backup.exists():
        shutil.copy2(path, backup)
    lines = path.read_text().splitlines(keepends=True)
    out: list[str] = []
    inside_section = False
    removed = 0
    for line in lines:
        stripped = line.strip()
        if stripped in SECTION_MARKERS:
            inside_section = "Begin" in stripped
            removed += 1
            continue
        if inside_section:
            removed += 1
            continue
        if any(identifier in line for identifier in IDENTIFIERS):
            removed += 1
            continue
        out.append(line)
    text = "".join(out)
    text = text.replace("packageProductDependencies = (\n\t\t\t);", "")
    text = text.replace("packageReferences = (\n\t\t\t);", "")
    path.write_text(text)
    print(f"removed {removed} lines; backup at {backup}")


if __name__ == "__main__":
    target = Path(
        sys.argv[1]
        if len(sys.argv) > 1
        else "macos/Runner.xcodeproj/project.pbxproj"
    ).resolve()
    main(target)
