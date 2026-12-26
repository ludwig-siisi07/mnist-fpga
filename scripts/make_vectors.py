"""Write testbench vectors into build/ using the exported mem/ files."""
import numpy as np

from float_reference import ROOT, SIZES, load_test_set
from quantize import BIAS_BITS, MEM, read_hex, scores_int, write_hex

BUILD = ROOT / "build"
IMAGES = slice(100, 110)  # not among the calibration images (0..99)


def load_exported():
    layers = []
    for i, (n_in, n_out) in enumerate(zip(SIZES, SIZES[1:])):
        w = read_hex(MEM / f"layer{i}_weights.mem", 4).reshape(n_out, n_in)
        b = read_hex(MEM / f"layer{i}_biases.mem", BIAS_BITS)
        layers.append((w, b))
    shifts = [int(line.split("=")[1]) for line in (MEM / "shifts.txt").read_text().split()]
    return layers, shifts


def main():
    layers, shifts = load_exported()
    pixels, labels = load_test_set()
    pixels = pixels[IMAGES].astype(np.uint8)
    scores = scores_int(layers, shifts, pixels)
    digits = np.argmax(scores, axis=1)

    BUILD.mkdir(exist_ok=True)
    write_hex(BUILD / "tb_images.mem", pixels, 8)
    write_hex(BUILD / "tb_scores.mem", scores, 32)
    write_hex(BUILD / "tb_digits.mem", digits, 4)
    print("test images:", f"{IMAGES.start}..{IMAGES.stop - 1}")
    print("predicted:  ", digits.tolist())
    print("labels:     ", labels[IMAGES].tolist())


if __name__ == "__main__":
    main()
