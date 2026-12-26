"""Run the model in floating point on the MNIST test set and report accuracy."""
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
SIZES = [784, 512, 256, 10]


def load_floats(name, count):
    data = np.fromfile(ROOT / name, dtype=np.float32)
    if data.size != count:
        raise ValueError(f"{name}: expected {count} values, found {data.size}")
    return data


def load_model():
    layers = []
    for i, (n_in, n_out) in enumerate(zip(SIZES, SIZES[1:])):
        w = load_floats(f"layer{i}_weights.bin", n_in * n_out).reshape(n_out, n_in)
        b = load_floats(f"layer{i}_biases.bin", n_out)
        layers.append((w, b))
    return layers


def load_test_set():
    images = (ROOT / "t10k-images-idx3-ubyte").read_bytes()
    labels = (ROOT / "t10k-labels-idx1-ubyte").read_bytes()
    assert np.frombuffer(images, ">u4", 4).tolist() == [2051, 10000, 28, 28]
    assert np.frombuffer(labels, ">u4", 2).tolist() == [2049, 10000]
    x = np.frombuffer(images, np.uint8, offset=16).reshape(10000, 784)
    y = np.frombuffer(labels, np.uint8, offset=8)
    return x.astype(np.float32), y


def predict(layers, x):
    for w, b in layers[:-1]:
        x = np.maximum(x @ w.T + b, 0)
    w, b = layers[-1]
    return np.argmax(x @ w.T + b, axis=1)


def main():
    layers = load_model()
    pixels, labels = load_test_set()

    for i, (w, b) in enumerate(layers):
        print(f"layer{i}: weights {w.min():.3f} to {w.max():.3f} "
              f"(std {w.std():.3f}), biases {b.min():.3f} to {b.max():.3f}")

    # 0.1307 and 0.3081 are the usual MNIST mean and standard deviation.
    scalings = {
        "pixel / 255": pixels / 255,
        "raw 0..255": pixels,
        "mean/std normalised": (pixels / 255 - 0.1307) / 0.3081,
        "-1..1": pixels / 127.5 - 1,
    }
    print()
    for name, x in scalings.items():
        correct = int((predict(layers, x) == labels).sum())
        print(f"{name:22s} {correct}/10000 = {correct / 100:.2f}%")


if __name__ == "__main__":
    main()
