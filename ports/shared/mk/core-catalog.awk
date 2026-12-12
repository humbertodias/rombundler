# Read a field for one core, list the catalog, or emit a batch for validation.
function trim(value) {
    sub(/^[[:space:]]+/, "", value)
    sub(/[[:space:]]+$/, "", value)
    return value
}

BEGIN {
    count = split(candidates, keys, /[[:space:]]+/)
    for (i = 1; i <= count; i++)
        selected[keys[i]] = 1
}

/^[[:space:]]*#/ { next }

{
    equals = index($0, "=")
    if (!equals)
        next
    name = substr($0, 1, equals - 1)
    if (name == "" || (field != "" && name != core) || (mode == "compatibility" && !(name in selected)))
        next
    if (seen[name]++)
        next

    record = substr($0, equals + 1)
    comma = index(record, ",")
    repo = trim(comma ? substr(record, 1, comma - 1) : record)
    if (repo == "")
        next
    remainder = comma ? substr(record, comma + 1) : ""
    comma = index(remainder, ",")
    branch = trim(comma ? substr(remainder, 1, comma - 1) : remainder)
    recipe = comma ? trim(substr(remainder, comma + 1)) : ""
    if (recipe == "")
        recipe = "make -f Makefile.libretro"

    markers = (index(recipe, "@cmake_config@") ? "|@cmake_config@" : "") \
              (index(recipe, "@cargo_config@") ? "|@cargo_config@" : "")

    if (field == "repo")
        print repo
    else if (field == "branch")
        print branch
    else if (field == "recipe")
        print recipe
    else if (field == "markers")
        print substr(markers, 2)
    else if (mode == "compatibility") {
        split(recipe, words, /[[:space:]]+/)
        print name "|" words[1] markers
    } else
        print name

    if (field != "")
        exit
}
