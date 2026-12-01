#!/usr/bin/env python3
"""Prints why tests failed, from `xcrun xcresulttool get test-results tests`
on stdin: one line per failure message, after its test's name. Swift
Testing writes these only into the result bundle, not into xcodebuild's
output, so CI adds them to the annotation of a failed run."""
import json
import sys


def walk(node, test, failed):
    kind = node.get("nodeType")
    name = node.get("name", "")
    if kind == "Test Case":
        test = name
        # Skipped tests carry a message too, "Test skipped".
        failed = node.get("result") == "Failed"
    if kind == "Failure Message" and failed:
        print(f"{test}: {name}")
    for child in node.get("children", []):
        walk(child, test, failed)


def main():
    try:
        data = json.load(sys.stdin)
    except ValueError:
        return
    for node in data.get("testNodes", []):
        walk(node, "", False)


main()
