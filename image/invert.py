#!/usr/bin/env -S uv run --script
#
# /// script
# dependencies = [
#   "pillow",
# ]
# ///

import sys
from pathlib import Path

from PIL import Image


def invert_image(input_path: str):
    path = Path(input_path)
    if not path.exists():
        print(f"Error: File not found: {path}")
        sys.exit(1)

    with Image.open(path) as img:
        img = img.convert("RGBA")

        r, g, b, a = img.split()
        inverted_img = Image.merge(
            "RGBA",
            (
                r.point(lambda x: 255 - x),
                g.point(lambda x: 255 - x),
                b.point(lambda x: 255 - x),
                a,
            ),
        )

    output_path = path.with_name(f"{path.stem}.inverted.png")

    inverted_img.save(output_path)
    print(f"Saved inverted image to {output_path}")


def main():
    if len(sys.argv) != 2:
        print("Usage: invert.py <image_path>")
        sys.exit(1)
    invert_image(sys.argv[1])


if __name__ == "__main__":
    main()
