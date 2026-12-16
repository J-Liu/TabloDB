#!/usr/bin/env python3
"""
Test script to verify appcast.xml insertion maintains proper formatting.
Run multiple times to simulate accumulated insertions.
"""

import re
import shutil
from datetime import datetime
from pathlib import Path


def insert_item(appcast_path: Path, version: str, build: int, signature: str, length: int) -> None:
    """Insert a new item at the top of the item list, matching CI behavior."""

    date_str = datetime.utcnow().strftime("%a, %d %b %Y %H:%M:%S +0000")

    # Build the new item with proper formatting (same as CI)
    new_item = f'''        <item>
            <title>Version {version}</title>
            <pubDate>{date_str}</pubDate>
            <sparkle:version>{build}</sparkle:version>
            <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
            <sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
            <enclosure
                url="https://github.com/J-Liu/TabloDB/releases/download/v{version}/TabloDB-{version}.zip"
                sparkle:edSignature="{signature}"
                length="{length}"
                type="application/octet-stream"/>
        </item>'''

    # Read existing file
    with open(appcast_path) as f:
        content = f.read()

    # Find the first <item> and insert before it
    match = re.search(r'( *)<item>', content)
    if match:
        indent = match.group(1)
        pos = match.start()
        content = content[:pos] + new_item + '\n' + indent + '<item>' + content[match.end():]
    else:
        # No existing items, insert after <language>
        content = re.sub(
            r'(<language>en</language>)',
            r'\1\n' + new_item,
            content,
            count=1
        )

    with open(appcast_path, "w") as f:
        f.write(content)


def check_formatting(appcast_path: Path) -> list[str]:
    """Check if formatting is correct. Returns list of issues found."""
    issues = []

    with open(appcast_path) as f:
        content = f.read()

    # Check that all items have consistent indentation
    items = re.findall(r'^( *)<item>', content, re.MULTILINE)
    if items:
        expected_indent = items[0]
        for i, indent in enumerate(items):
            if indent != expected_indent:
                issues.append(f"Item {i+1} has inconsistent indentation: '{indent}' (expected '{expected_indent}')")

    # Check for empty lines between items (should not have extra empty lines)
    if '\n\n\n' in content:
        issues.append("Found multiple consecutive empty lines")

    # Check that items are properly nested
    lines = content.split('\n')
    in_item = False
    for i, line in enumerate(lines):
        stripped = line.strip()
        if stripped == '<item>':
            in_item = True
            # Check that <item> has 8 spaces indentation
            if not line.startswith('        <item>'):
                issues.append(f"Line {i+1}: <item> should have 8 spaces, got: '{line[:20]}...'")
        elif stripped == '</item>':
            in_item = False
            if not line.startswith('        </item>'):
                issues.append(f"Line {i+1}: </item> should have 8 spaces, got: '{line[:20]}...'")
        elif in_item and stripped and not stripped.startswith('<!--'):
            # Inside item, should have 12 spaces
            if not line.startswith('            '):
                issues.append(f"Line {i+1}: Content inside <item> should have 12 spaces, got: '{line[:20]}...'")

    return issues


def count_items(appcast_path: Path) -> int:
    """Count number of items in appcast."""
    with open(appcast_path) as f:
        content = f.read()
    return len(re.findall(r'<item>', content))


def main():
    appcast_path = Path("docs/appcast.xml")

    # Backup original
    backup_path = Path("docs/appcast.xml.backup")
    shutil.copy(appcast_path, backup_path)

    try:
        print("=" * 60)
        print("Testing appcast.xml insertion formatting")
        print("=" * 60)

        # Initial state
        print(f"\nInitial items: {count_items(appcast_path)}")
        issues = check_formatting(appcast_path)
        if issues:
            print("Initial issues:")
            for issue in issues:
                print(f"  - {issue}")
        else:
            print("Initial formatting: OK")

        # Simulate multiple insertions
        test_versions = [
            ("0.2.0", 10, "AAAA" * 20 + "==", 16000000),
            ("0.2.1", 11, "BBBB" * 20 + "==", 16100000),
            ("0.2.2", 12, "CCCC" * 20 + "==", 16200000),
            ("0.2.3", 13, "DDDD" * 20 + "==", 16300000),
            ("0.2.4", 14, "EEEE" * 20 + "==", 16400000),
        ]

        for version, build, sig, length in test_versions:
            print(f"\nInserting version {version}...")
            insert_item(appcast_path, version, build, sig, length)

            issues = check_formatting(appcast_path)
            if issues:
                print(f"  Issues after insertion:")
                for issue in issues:
                    print(f"    - {issue}")
            else:
                print(f"  Formatting: OK (total items: {count_items(appcast_path)})")

        # Final state
        print("\n" + "=" * 60)
        print(f"Final items: {count_items(appcast_path)}")
        issues = check_formatting(appcast_path)
        if issues:
            print("FINAL ISSUES FOUND:")
            for issue in issues:
                print(f"  - {issue}")
            print("\n❌ Test FAILED - formatting was corrupted")
        else:
            print("Final formatting: OK")
            print("\n✅ Test PASSED - formatting maintained after multiple insertions")

        # Show a snippet of the result
        print("\n" + "=" * 60)
        print("First 50 lines of result:")
        print("=" * 60)
        with open(appcast_path) as f:
            for i, line in enumerate(f):
                if i >= 50:
                    break
                print(f"{i+1:3}: {line}", end='')

    finally:
        # Restore backup
        shutil.copy(backup_path, appcast_path)
        backup_path.unlink()
        print("\n" + "=" * 60)
        print("Restored original appcast.xml")


if __name__ == "__main__":
    main()
