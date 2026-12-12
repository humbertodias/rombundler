"""Check workflow dispatch choices against the build registry."""

from collections import Counter
from pathlib import Path
import sys

import yaml

from registry import catalog, read_ports


def check_choice(path, name, config, expected):
    label = f"{path}: workflow_dispatch.inputs.{name}"
    if not isinstance(config, dict) or config.get("type") != "choice":
        yield f"{label}: expected a choice input"
        return

    options = config.get("options")
    if not isinstance(options, list) or any(not isinstance(option, str) for option in options):
        yield f"{label}: options must be a list of strings"
        return

    counts = Counter(options)
    for problem, values in (
        ("missing options", expected - counts.keys()),
        ("unexpected options", counts.keys() - expected),
        ("duplicate options", [option for option, count in counts.items() if count > 1]),
    ):
        if values:
            yield f"{label}: {problem}: {', '.join(sorted(values))}"

    if "default" in config and config["default"] not in options:
        yield f"{label}: default {config['default']!r} is missing from options"


def main():
    ports = read_ports()
    platforms = {"all", *ports}
    core_platforms = {"all", *(port for port, data in ports.items() if data["has_core_build"])}
    cores = {"all", "dummy", *(key.lower() for key in catalog())}
    linkage = {"auto", "0", "1"}
    expected = {
        "ci": {"platform": platforms, "core": cores, "static": linkage},
        "cd": {"platform": platforms, "core": cores, "static": linkage},
        "cores": {"platform": core_platforms, "core": cores, "static": linkage},
    }

    errors = []
    for name, choices in expected.items():
        path = Path(".github/workflows") / f"{name}.yml"
        try:
            workflow = yaml.safe_load(path.read_text()) or {}
        except yaml.YAMLError as error:
            errors.append(f"{path}: {error}")
            continue
        # PyYAML can interpret the unquoted workflow key "on" as a boolean.
        events = workflow.get("on", workflow.get(True, {})) or {}
        dispatch = events.get("workflow_dispatch") or {}
        inputs = dispatch.get("inputs") or {}
        for choice, options in choices.items():
            errors.extend(check_choice(path, choice, inputs.get(choice), options))

    if errors:
        sys.exit("\n".join(errors))
    print("CI, CD and Cores dropdowns match the port and core registries.")


if __name__ == "__main__":
    main()
