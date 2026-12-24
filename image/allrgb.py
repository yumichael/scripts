#!/usr/bin/env -S uv run --script
#
# /// script
# dependencies = [
#   "imageio",
#   "numba",
# ]
# ///

import sys

import imageio.v3 as iio
import numpy as np
from numba import njit


@njit(cache=True)
def check_image_allrgb(image):
    assert len(image.shape) == 3
    assert image.shape[-1] in (3, 4)
    assert image.shape[0] * image.shape[1] == 256**3, "Image does not have 256**3 pixels."
    lookup = np.zeros((256,) * 3, dtype=np.bool_)
    for i in range(image.shape[0]):
        for j in range(image.shape[1]):
            if image.shape[-1] == 3:
                r, g, b = image[i, j]
            else:
                r, g, b, a = image[i, j]
                assert a == 255, "Script expects all alpha values to be 255."
            assert not lookup[r, g, b], "Image has repeated color."
            lookup[r, g, b] = True
    assert lookup.all(), "Image does not contain all RGB values."


def check_allrgb(file_path):
    image = iio.imopen(file_path, 'r').read()
    check_image_allrgb(image)


if __name__ == '__main__':
    if len(sys.argv) != 2:
        print("Usage: allrgb.py <image_path>")
        sys.exit(1)
    check_allrgb(sys.argv[1])
