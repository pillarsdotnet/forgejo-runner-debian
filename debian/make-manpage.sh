#!/bin/bash
# Build a manual page for a subcommand-driven binary from the binary itself.
#
# ADAPTED FROM uv-debian's script of the same name, with one real difference:
# that one reads a clap dispatcher, which heads its subcommand list
# "Commands:", while this binary is cobra-based and heads it "Available
# Commands:". A verbatim copy produced a page with no COMMANDS section at all
# and no error, which is the quiet kind of wrong - the page builds, installs
# and documents a third of the program. The pattern below accepts either
# heading so the script stays usable for the next package of either shape.
#
# "help" IS EXCLUDED from the generated sections. cobra lists it as a command
# and "forgejo-runner help help" is a page about asking for pages.
#
# SCOPE, STATED HONESTLY: the FIRST level only. "forgejo-runner completion
# bash" and the rest have their own subcommands, and recursing into all of
# them would multiply the page for diminishing return. SEE ALSO says so.
#
# Usage: make-manpage.sh <binary> <version> <output.1> <one-line description>
set -euo pipefail

binary="${1:?usage: $0 <binary> <version> <output> <description>}"
version="${2:?}"
output="${3:?}"
description="${4:?}"
include="$(mktemp)"
trap 'rm -f "$include"' EXIT

# Roff reads a leading "." or "'" as a request and a backslash as an escape,
# and help output contains all three. "\&" is a zero-width character, so
# prefixing every line makes it safe whatever it starts with; the backslash
# doubling must come first or it would eat the prefix.
roff_escape() {
    sed -e 's/\\/\\e/g' -e 's/^/\\\&/'
}

commands="$("$binary" --help 2>/dev/null \
    | sed -n '/^\(Available \)\?Commands:/,/^$/p' \
    | sed -n 's/^  \([a-z][a-z-]*\) .*/\1/p' \
    | grep -vx help || true)"

{
    if [ -n "$commands" ]; then
        printf '[COMMANDS]\n'
        printf 'Generated from\n.B %s help <command>\n' "$(basename "$binary")"
        printf 'at package build time, so it matches the installed version.\n'
        printf 'Subcommands of these commands are not reproduced here; see\n'
        printf '.B %s help <command> <subcommand>\\fR.\n' "$(basename "$binary")"
        while read -r command; do
            [ -n "$command" ] || continue
            printf '.SS %s\n' "$command"
            printf '.nf\n'
            "$binary" help "$command" 2>/dev/null | roff_escape
            printf '.fi\n'
        done <<< "$commands"
    fi
} > "$include"

# --include ONLY IF THERE IS SOMETHING TO INCLUDE: help2man rejects an empty
# include file outright ("no valid information found").
if [ -s "$include" ]; then
    help2man --no-info --section=1 \
        --name="$description" \
        --version-string="$version" \
        --include="$include" \
        "$binary" > "$output"
else
    help2man --no-info --section=1 \
        --name="$description" \
        --version-string="$version" \
        "$binary" > "$output"
fi
