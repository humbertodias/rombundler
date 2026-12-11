"""Plan CI jobs from the metadata exposed by the port Makefiles."""

import json
import os
from pathlib import Path
import subprocess
import sys


def compact(data):
    return json.dumps(data, separators=(",", ":"))


def read_ports():
    metadata = subprocess.check_output(
        [os.environ.get("REGISTRY_MAKE", "make"), "--no-print-directory", "-s", "metadata"],
        text=True,
    )
    ports = {}
    artifacts = set()
    for line in metadata.splitlines():
        kind, port, *fields = line.split("\t")
        if kind == "frontend":
            allowed, rows = fields
            entries = []
            for row in rows.split():
                artifact, runner, variant, timeout, docker_platform = row.split("|")
                if not artifact or artifact in artifacts or not runner or not docker_platform:
                    raise ValueError(f"Invalid or duplicate CI target {row!r} for {port}")
                artifacts.add(artifact)
                entries.append(dict(platform=port, artifact=artifact, runner=runner,
                                    extra=variant, timeout=int(timeout),
                                    docker_platforms=docker_platform, fetch_core=False))
            if not entries:
                raise ValueError(f"No CI targets defined for {port}")
            ports[port] = dict(entries=entries, allowed=allowed.split(), exclude=[],
                               push=[], skip=True, fetch_core=False)
        elif kind == "libretro":
            allowed, exclude, push, skip = fields
            ports[port].update(allowed=allowed.split(), exclude=exclude.split(), push=push.split(),
                               skip=skip == "1", fetch_core=True)
            for entry in ports[port]["entries"]:
                entry["fetch_core"] = True
        else:
            raise ValueError(f"Unknown metadata type: {kind}")
    return ports


def core_key(value):
    return value.upper().replace("-", "_")


def catalog():
    return [line.split("=", 1)[0] for line in Path("cores.env").read_text().splitlines()
            if "=" in line and not line.lstrip().startswith("#")]


def select_core(value, keys):
    key = core_key(value or "dummy")
    if key == "DUMMY":
        return "dummy"
    if key in keys:
        return key
    raise ValueError(f"Unknown core {value!r} (see cores.env)")


def supports(port, core):
    key = core_key(core)
    return key not in port["exclude"] and (not port["allowed"] or key in port["allowed"])


def plan(action):
    ports = read_ports()
    platform = os.environ.get("PLATFORM") or "all"
    if platform != "all" and platform not in ports:
        raise ValueError(f"Unknown build platform: {platform}")
    selected = ports if platform == "all" else {platform: ports[platform]}

    if action == "port-matrix":
        print(compact({"include": [row for p in selected.values() for row in p["entries"]]}))
        return

    keys = catalog()
    if action == "ci-plan":
        core = select_core(os.environ.get("CORE"), keys)
        rows = []
        for port, data in selected.items():
            if supports(data, core):
                rows.extend(data["entries"])
            elif platform != "all" or not data["skip"]:
                raise ValueError(f"{core} has no libretro build for {port}. Select a compatible platform.")
        print(f"core={core}")
        print("matrix=" + compact({"include": rows}))
        return

    event = os.environ.get("EVENT_NAME")
    requested = os.environ.get("CORE_INPUT") or "dummy"
    if action == "cd-plan":
        if event == "release" or (requested == "all" and platform != "all"
                                  and ports[platform]["allowed"] == ["DUMMY"]):
            requested = "dummy"
        cores = keys if requested == "all" else [select_core(requested, keys)]
        if requested == "all" and platform != "all" and ports[platform]["allowed"]:
            cores = [key for key in cores if supports(ports[platform], key)]
        print("cores=" + compact([key.lower() for key in cores]))
        return

    if action == "cores-plan":
        if platform != "all" and not ports[platform]["fetch_core"]:
            raise ValueError(f"No libretro build for {platform}")
        if event == "push":
            cores = ["GENESIS_PLUS_GX", "SNES9X2010"]
        else:
            cores = keys if requested == "all" else [select_core(requested, keys)]
        builds = []
        for port, data in selected.items():
            if not data["fetch_core"]:
                continue
            candidates = data["push"] if event == "push" and data["push"] else cores
            compatible = [key.lower() for key in candidates
                          if key.lower() != "dummy" and supports(data, key)]
            if compatible:
                row = data["entries"][0]
                builds.append(dict(port=port, runner=row["runner"],
                                   docker_platforms=row["docker_platforms"], cores=compact(compatible)))
        print("builds=" + compact(builds))
        return
    raise ValueError(f"Unknown planner: {action}")


if __name__ == "__main__":
    try:
        plan(sys.argv[1])
    except (ValueError, OSError, subprocess.CalledProcessError) as exc:
        sys.exit(str(exc))
