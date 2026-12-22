#!/bin/sh
# Runs the text and audio checks on this Mac. Doesn't need Xcode.
set -e
cd "$(dirname "$0")/.."
out=$(mktemp -d)
swiftc -o "$out/tests" Tests/main.swift Shared/TextCleanup.swift Shared/Audio.swift \
  Keyboard/WordGuesser.swift Keyboard/KnownWords.swift Keyboard/NextWords.swift Keyboard/Typist.swift
"$out/tests"
