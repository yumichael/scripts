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


def scale_image(input_path: str, n: int):
    # Validate inputs
    path = Path(input_path)
    if not path.exists():
        print(f"Error: File not found: {path}")
        sys.exit(1)
    if n <= 0:
        print("Error: Scale factor n must be a positive integer.")
        sys.exit(1)

    # Open the image
    with Image.open(path) as img:

        # Compute new size
        width, height = img.size
        new_size = (width * n, height * n)

        # Use NEAREST neighbor to replicate pixels exactly
        scaled_img = img.resize(new_size, Image.NEAREST)

    # Build output filename
    output_path = path.with_name(f"{path.stem}.{n}.png")

    # Save as PNG
    scaled_img.save(output_path)
    print(f"Saved scaled image to {output_path}")


def main():
    if len(sys.argv) != 3:
        print("Usage: scale_pixels.py <image_path> <n>")
        sys.exit(1)
    scale_image(sys.argv[1], int(sys.argv[2]))


if __name__ == "__main__":
    main()
