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
        port, rows, exclude, push, core_platform, method, shared_ext, toolchain_config, bundle_shared = line.split("\t")
        has_core_build = bool(core_platform)
        bundle_core = has_core_build and (not shared_ext or bundle_shared == "1")
        entries = []
        for row in rows.split():
            artifact, runner, variant, timeout, docker_platform = row.split("|")
            if not artifact or artifact in artifacts or not runner or not docker_platform:
                raise ValueError(f"Invalid or duplicate CI target {row!r} for {port}")
            artifacts.add(artifact)
            entries.append(dict(platform=port, artifact=artifact, runner=runner,
                                extra=variant, timeout=int(timeout),
                                docker_platforms=docker_platform, fetch_core=bundle_core))
        if not entries:
            raise ValueError(f"No CI targets defined for {port}")
        ports[port] = dict(entries=entries, exclude=exclude.split(), push=push.split(),
                           has_core_build=has_core_build, bundle_core=bundle_core,
                           shared_core=bool(shared_ext), method=method,
                           toolchain_config=set(toolchain_config.split()))
    return ports


def core_key(value):
    return value.upper().replace("-", "_")


def catalog():
    cores = {}
    for line in Path("cores.env").read_text().splitlines():
        if "=" in line and not line.lstrip().startswith("#"):
            key, record = line.split("=", 1)
            command = record.partition(",")[2].partition(",")[2]
            words = command.split()
            toolchain_config = {marker for marker in ("@cmake_config@", "@cargo_config@") if marker in command}
            cores[key] = (words[0] if words else "make", toolchain_config)
    return cores


def select_core(value, keys):
    key = core_key(value or "dummy")
    if key == "DUMMY":
        return "dummy"
    if key in keys:
        return key
    raise ValueError(f"Unknown core {value!r} (see cores.env)")


def supports(port, core, cores):
    if core == "dummy":
        return True
    if not port["has_core_build"] or core in port["exclude"]:
        return False
    method, toolchain_config = cores[core]
    if toolchain_config:
        return toolchain_config <= port["toolchain_config"]
    return not port["method"] or port["method"] == method


def select_pairs(ports, requested, cores, push=False, standalone=False, linkage="auto"):
    explicit = requested != "all" and not push
    default_cores = [select_core(requested, cores)] if explicit else cores
    for name, port in ports.items():
        if standalone and not port["has_core_build"]:
            continue
        if push:
            candidates = [select_core(core, cores) for core in
                          (port["push"] or ["GENESIS_PLUS_GX", "SNES9X2010"])]
        elif requested == "all" and len(ports) == 1 and not port["bundle_core"] and not standalone:
            candidates = ["dummy"]
        else:
            candidates = default_cores

        for core in candidates:
            if standalone and core == "dummy":
                continue
            if (standalone or core == "dummy" or port["bundle_core"]) and supports(port, core, cores):
                if linkage == "1" and port["shared_core"] and core != "dummy" and cores[core][0] != "make":
                    if explicit and len(ports) == 1:
                        raise ValueError(f"{core} has no static Libretro recipe for {name}.")
                    continue
                yield name, core
            elif explicit and len(ports) == 1:
                if not standalone and port["has_core_build"] and not port["bundle_core"]:
                    raise ValueError(f"Use the Cores workflow for {name} and load the library at runtime.")
                raise ValueError(f"{core} has no libretro build for {name}. Select a compatible platform.")


def frontend_rows(pairs, ports):
    return [dict(row, core=core) for name, core in pairs for row in ports[name]["entries"]]


def frontend_builds(pairs, ports):
    # Each core gets its own port matrix so all cores fit under the Actions matrix limit.
    by_core = {}
    for name, core in pairs:
        by_core.setdefault(core, []).append((name, core))
    builds = []
    for core, core_pairs in by_core.items():
        rows = frontend_rows(core_pairs, ports)
        for row in rows:
            row.pop("fetch_core")
        builds.append(dict(core=core.lower(), matrix=compact({"include": rows})))
    return builds


def core_build(port, cores, ports):
    row = ports[port]["entries"][0]
    return dict(port=port, runner=row["runner"], docker_platforms=row["docker_platforms"],
                cores=compact([core.lower() for core in cores]))


def plan(action):
    ports = read_ports()
    platform = os.environ.get("PLATFORM") or "all"
    if platform != "all" and platform not in ports:
        raise ValueError(f"Unknown build platform: {platform}")
    selected = ports if platform == "all" else {platform: ports[platform]}

    if action == "port-matrix":
        print(compact({"include": [row for p in selected.values() for row in p["entries"]]}))
        return

    cores = catalog()
    event = os.environ.get("EVENT_NAME")
    requested = os.environ.get("CORE_INPUT") or "dummy"
    linkage = "auto" if action == "cd-plan" and event == "release" else os.environ.get("STATIC") or "auto"
    if linkage not in ("auto", "0", "1"):
        raise ValueError("STATIC must be auto, 0, or 1")
    if linkage == "0":
        selected = {name: port for name, port in selected.items()
                    if port["has_core_build"] and port["shared_core"]}
        if not selected:
            raise ValueError(f"STATIC=0 requires a platform that builds shared cores. Got {platform}.")

    if action == "ci-plan":
        requested = os.environ.get("CORE") or "dummy"
        pairs = list(select_pairs(selected, requested, cores, linkage=linkage))
        if not pairs:
            raise ValueError(f"No compatible platform for {requested} with STATIC={linkage}.")
        if os.environ.get("CI_GROUPED") == "1":
            print("builds=" + compact(frontend_builds(pairs, selected)))
        else:
            print("matrix=" + compact({"include": frontend_rows(pairs, selected)}))
        return

    if action == "cd-plan":
        pairs = list(select_pairs(selected, "dummy" if event == "release" else requested, cores,
                                  linkage=linkage))
        if not pairs:
            raise ValueError(f"No compatible platform for {requested} with STATIC={linkage}.")
        builds = frontend_builds(pairs, selected)
        if event == "release" and "wasm" in selected:
            wasm_cores = [core for core in ("GENESIS_PLUS_GX", "SNES9X2010", "ZEEBX")
                          if core in cores and supports(ports["wasm"], core, cores)]
        else:
            wasm_cores = [core for name, core in pairs if name == "wasm" and core != "dummy"]
        print("builds=" + compact(builds))
        wasm_build = core_build("wasm", wasm_cores, selected) if wasm_cores else None
        print("wasm_build=" + compact(wasm_build))
        return

    if action == "cores-plan":
        if platform != "all" and not ports[platform]["has_core_build"]:
            raise ValueError(f"No libretro build for {platform}")
        by_port = {}
        for name, core in select_pairs(selected, requested, cores, push=event == "push",
                                       standalone=True, linkage=linkage):
            by_port.setdefault(name, []).append(core)
        if not by_port and core_key(requested) != "DUMMY" and event != "push":
            raise ValueError(f"No compatible platform for {requested} with STATIC={linkage}.")
        builds = [core_build(name, cores, selected) for name, cores in by_port.items()]
        print("builds=" + compact(builds))
        return
    raise ValueError(f"Unknown planner: {action}")


if __name__ == "__main__":
    try:
        plan(sys.argv[1])
    except (ValueError, OSError, subprocess.CalledProcessError) as exc:
        sys.exit(str(exc))
