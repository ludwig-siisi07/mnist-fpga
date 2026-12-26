"""Quantise the model to 4-bit weights, export memory files and measure accuracy.

Integer inference, per layer:
    acc = weights * inputs + bias                      (integers)
    hidden layers: out = min((max(acc, 0) + half) >> shift, 255)
    last layer:    class = index of the largest acc
"""
import numpy as np

from float_reference import ROOT, load_model, load_test_set, predict

MEM = ROOT / "mem"
CALIBRATION = slice(0, 100)  # first 100 test images, labels not used
WEIGHT_MAX = 7               # signed 4-bit, symmetric: -7..7
BIAS_BITS = 32


def weight_scale(w):
    """Scale with the smallest squared rounding error. Uses the weights only."""
    def error(s):
        q = np.clip(np.rint(w / s), -WEIGHT_MAX, WEIGHT_MAX)
        return np.sum((q * s - w) ** 2)

    largest = np.abs(w).max() / WEIGHT_MAX
    return min(largest * np.linspace(0.2, 1.0, 161), key=error)


def requantise(acc, shift):
    half = (1 << shift) >> 1
    return np.minimum((np.maximum(acc, 0) + half) >> shift, 255)


def quantise(layers, calibration_pixels):
    """Return integer (weights, bias) per layer, the shifts and the weight scales."""
    a = calibration_pixels.astype(np.int32)
    input_scale = 1 / 255
    qlayers, shifts, scales = [], [], []
    for i, (w, b) in enumerate(layers):
        s_w = weight_scale(w)
        q_w = np.clip(np.rint(w / s_w), -WEIGHT_MAX, WEIGHT_MAX).astype(np.int32)
        acc_scale = input_scale * s_w
        q_b = np.rint(b / acc_scale).astype(np.int32)
        qlayers.append((q_w, q_b))
        scales.append(float(s_w))
        if i < len(layers) - 1:
            acc = a @ q_w.T + q_b
            shift = 0  # smallest shift with no saturation on the calibration set
            while ((int(acc.max()) + ((1 << shift) >> 1)) >> shift) > 255:
                shift += 1
            shifts.append(shift)
            a = requantise(acc, shift)
            input_scale = acc_scale * 2 ** shift
    return qlayers, shifts, scales


def write_hex(path, values, bits):
    """One two's-complement value per line."""
    digits, mask = bits // 4, (1 << bits) - 1
    text = "".join(f"{v & mask:0{digits}x}\n" for v in values.ravel().tolist())
    path.write_text(text, newline="\n")


def read_hex(path, bits):
    values = np.array([int(t, 16) for t in path.read_text().split()], np.int64)
    values[values >= 1 << (bits - 1)] -= 1 << bits
    return values.astype(np.int32)


def export(qlayers, shifts):
    MEM.mkdir(exist_ok=True)
    for i, (w, b) in enumerate(qlayers):
        write_hex(MEM / f"layer{i}_weights.mem", w, 4)
        write_hex(MEM / f"layer{i}_biases.mem", b, BIAS_BITS)
    lines = "".join(f"layer{i}_shift={s}\n" for i, s in enumerate(shifts))
    (MEM / "shifts.txt").write_text(lines, newline="\n")


def reload(qlayers):
    """Read the exported files back so accuracy is measured on what was written."""
    loaded = []
    for i, (w, b) in enumerate(qlayers):
        lw = read_hex(MEM / f"layer{i}_weights.mem", 4).reshape(w.shape)
        lb = read_hex(MEM / f"layer{i}_biases.mem", BIAS_BITS)
        assert np.array_equal(lw, w) and np.array_equal(lb, b)
        loaded.append((lw, lb))
    return loaded


def scores_int(qlayers, shifts, pixels):
    """The 10 last-layer accumulators for each image."""
    a = pixels.astype(np.int32)
    for (w, b), shift in zip(qlayers[:-1], shifts):
        a = requantise(a @ w.T + b, shift)
    w, b = qlayers[-1]
    return a @ w.T + b


def predict_int(qlayers, shifts, pixels):
    return np.argmax(scores_int(qlayers, shifts, pixels), axis=1)


def main():
    layers = load_model()
    pixels, labels = load_test_set()
    pixels = pixels.astype(np.uint8)

    qlayers, shifts, scales = quantise(layers, pixels[CALIBRATION])
    export(qlayers, shifts)
    qlayers = reload(qlayers)

    for i, ((w, b), s) in enumerate(zip(qlayers, scales)):
        # Largest possible |acc| for any 8-bit input, to size the accumulator.
        bound = int((np.abs(w).sum(axis=1) * 255 + np.abs(b)).max())
        print(f"layer{i}: weight scale {s:.5f}, zero weights {np.mean(w == 0):.1%}, "
              f"bias {b.min()} to {b.max()}, "
              f"accumulator needs {bound.bit_length() + 1} signed bits")
    print("shifts:", shifts)

    predicted = predict_int(qlayers, shifts, pixels)
    reference = predict(layers, pixels.astype(np.float32) / 255)
    for name, part in [("all 10000", slice(None)), ("9900 not used for calibration", slice(100, None))]:
        n = labels[part].size
        q = int((predicted[part] == labels[part]).sum())
        f = int((reference[part] == labels[part]).sum())
        print(f"{name}: integer {q}/{n} = {q / n:.2%}, float {f}/{n} = {f / n:.2%}")
    print("same answer as float:", int((predicted == reference).sum()), "/ 10000")


if __name__ == "__main__":
    main()
