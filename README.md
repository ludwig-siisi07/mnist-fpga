# MNIST digit recogniser in VHDL

This project reads a 28 x 28 image of a handwritten digit and says which digit
(0 to 9) it is. The hardware is written in VHDL for the chip on the PYNQ-Z2 board
(`xc7z020clg400-1`). It has been tested in Vivado 2026.1 simulation, not on a board.

Trained model weights and model description (model_meta.txt) provided by Angel Aseda Pinto.

## How it works

- The network has three layers: 784 inputs, then 512, 256 and 10 neurons.
- The weights are shrunk to 4 bits so they fit inside the chip.
- One multiply-and-add unit does all the work, one weight per clock cycle.
- The digit with the highest of the 10 scores is the answer.

## Files

| File or folder | What it is |
|---|---|
| `model_meta.txt`, `layer*.bin` | The trained model (32-bit floating point) |
| `mem/` | The 4-bit weights, biases and shift values used by the hardware |
| `vhdl/mac.vhd` | The multiply-and-add unit |
| `vhdl/rom.vhd` | Memory for weights and biases |
| `vhdl/ram.vhd` | Memory for pixels and layer outputs |
| `vhdl/mnist_top.vhd` | The top level: runs the three layers and picks the digit |
| `vhdl/tb_mnist.vhd` | The testbench: checks the hardware against Python |
| `scripts/float_reference.py` | Measures the accuracy of the original model |
| `scripts/quantize.py` | Makes `mem/` and measures the 4-bit accuracy |
| `scripts/make_vectors.py` | Makes the test data for the testbench |
| `scripts/sim.tcl` | Runs the simulation |
| `scripts/build.tcl`, `scripts/clock.xdc` | Builds the design with a 100 MHz clock |

## How to run it

You need:

- Python with NumPy
- Vivado 2026.1
- The MNIST test files `t10k-images-idx3-ubyte` and `t10k-labels-idx1-ubyte`
  (unzipped, in the project folder). They are not included here. See
  [about MNIST](https://en.wikipedia.org/wiki/MNIST_database).

In the project folder:

```
python scripts/float_reference.py
python scripts/quantize.py
python scripts/make_vectors.py
```

Then, in PowerShell, from the `build` folder that the last command creates
(change the Vivado path if yours is different):

```
cd build
C:\AMDDesignTools\2026.1\Vivado\bin\vivado.bat -mode batch -source ..\scripts\sim.tcl
```

It should end with `SIMULATION PASSED`.

To build the design and then simulate the built circuit on one image (the build
takes much longer than the simulation):

```
C:\AMDDesignTools\2026.1\Vivado\bin\vivado.bat -mode batch -source ..\scripts\build.tcl
C:\AMDDesignTools\2026.1\Vivado\bin\vivado.bat -mode batch -source ..\scripts\sim.tcl -tclargs netlist
```

The reports are `utilization.rpt` and `timing.rpt` in `build`.

## Results

### Accuracy (measured in Python on 10,000 test images)

| Model | Accuracy |
|---|---|
| Original (floating point) | 98.77% |
| 4-bit (what the hardware computes) | 98.47% |

Pixel values are divided by 255 for the original model. The two shift values were
chosen using the first 100 test images, without their labels. On the other 9,900
images the 4-bit model scores 98.46%.

### Simulation

- 10 test images (numbers 100 to 109): all 100 scores and all 10 digits match Python.
- The built circuit, simulated without delays on 1 image: matches Python.
- One image takes 541,265 clock cycles, about 5.4 ms at 100 MHz.

### Chip usage and timing (after place and route)

| Resource | Used | Available |
|---|---|---|
| LUTs | 180 | 53,200 |
| Flip-flops | 659 | 106,400 |
| Block RAM tiles | 70.5 | 140 |
| DSP blocks | 1 | 220 |

The design meets 100 MHz timing: worst setup slack +2.370 ns, worst hold slack
+0.056 ns.

## Limitations

- Not yet tested on a board.
- No bitstream. The build is "out of context": no pin assignments and no
  connection to the board's processor. Timing of the input and output pins was
  not checked.
- Accuracy was measured in Python. The hardware was only checked against Python
  on the images listed above.
- `model_meta.txt` does not say how pixels were scaled in training. Dividing by
  255 gave the best result of the options tried.

## Next steps

None of these has been done yet.

1. Simulate more images.
2. Add more multiply-and-add units to make it faster.
3. Connect it to the board's processor.
4. Make a bitstream and test on a PYNQ-Z2.
