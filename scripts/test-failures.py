#!/usr/bin/env python3
"""Prints why tests failed, from `xcrun xcresulttool get test-results tests`
on stdin: one line per failure message, after its test's name. Swift
Testing writes these only into the result bundle, not into xcodebuild's
output, so CI adds them to the annotation of a failed run."""
import json
import sys


def walk(node, test):
    kind = node.get("nodeType")
    name = node.get("name", "")
    if kind == "Test Case":
        test = name
    if kind == "Failure Message":
        print(f"{test}: {name}")
    for child in node.get("children", []):
        walk(child, test)


def main():
    try:
        data = json.load(sys.stdin)
    except ValueError:
        return
    for node in data.get("testNodes", []):
        walk(node, "")


main()
