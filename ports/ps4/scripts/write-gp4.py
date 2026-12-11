#!/usr/bin/env python3
# Adapted from HAMOOPI platforms/ps4. GPL-2.0, see ../docs/packaging.LICENSE.
"""Write a gp4 whose directory tree matches the files being packed.

create-gp4 only emits the sample directories (sce_sys, sce_module, assets).
PkgTool then fails when a file lives in any other directory.
"""

import datetime
import sys
from pathlib import Path
from xml.sax.saxutils import escape


def main() -> None:
    root = Path(sys.argv[1])
    content_id = sys.argv[2]
    out = Path(sys.argv[3])
    skip_names = {"rombundler.elf", "rombundler.oelf", "pkg.gp4"}
    files = []
    directories = set()
    for path in root.rglob("*"):
        if not path.is_file() or path.name in skip_names or path.suffix == ".pkg":
            continue
        relative = path.relative_to(root)
        files.append(relative.as_posix())
        parent = relative.parent
        while parent != Path("."):
            directories.add(parent.as_posix())
            parent = parent.parent

    tree = {}
    for directory in sorted(directories):
        node = tree
        for part in directory.split("/"):
            node = node.setdefault(part, {})

    def emit_dirs(node: dict, indent: str) -> list[str]:
        lines = []
        for name in sorted(node):
            child = node[name]
            if child:
                lines.append(f'{indent}<dir targ_name="{escape(name)}">')
                lines.extend(emit_dirs(child, indent + "\t"))
                lines.append(f"{indent}</dir>")
            else:
                lines.append(f'{indent}<dir targ_name="{escape(name)}" />')
        return lines

    stamp = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    file_lines = [
        f'\t\t<file targ_path="{escape(path)}" orig_path="{escape(path)}" />'
        for path in sorted(files)
    ]
    lines = [
        '<?xml version="1.0"?>',
        '<psproject xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" fmt="gp4" version="1000">',
        "\t<volume>",
        "\t\t<volume_type>pkg_ps4_app</volume_type>",
        "\t\t<volume_id>PS4VOLUME</volume_id>",
        f"\t\t<volume_ts>{stamp}</volume_ts>",
        f'\t\t<package content_id="{escape(content_id)}" passcode="00000000000000000000000000000000"',
        '\t\t\tstorage_type="digital50" app_type="full" />',
        '\t\t<chunk_info chunk_count="1" scenario_count="1">',
        "\t\t\t<chunks>",
        '\t\t\t\t<chunk id="0" layer_no="0" label="Chunk #0" />',
        "\t\t\t</chunks>",
        '\t\t\t<scenarios default_id="0">',
        '\t\t\t\t<scenario id="0" type="sp" initial_chunk_count="1" label="Scenario #0">0</scenario>',
        "\t\t\t</scenarios>",
        "\t\t</chunk_info>",
        "\t</volume>",
        '\t<files img_no="0">',
        *file_lines,
        "\t</files>",
        "\t<rootdir>",
        *emit_dirs(tree, "\t\t"),
        "\t</rootdir>",
        "</psproject>",
        "",
    ]
    out.write_text("\n".join(lines))


if __name__ == "__main__":
    main()
