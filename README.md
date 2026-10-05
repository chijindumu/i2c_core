# I2C Master and Slave in Verilog

A small Verilog learning project implementing an I2C master and slave, together with a testbench that simulates communication over shared SDA and SCL lines.

## Contents

- `i2c_master.v` - Master controller. Accepts a 7-bit slave address, read/write selection, transmit data, and byte-count input; exposes received data and a `done` signal.
- `i2c_slave.v` - Slave controller. Its default 7-bit address is decimal `89` (`0x59`); it receives and transmits data and exposes a `done` signal.
- `i2c_tb.v` - Testbench connecting the master and slave, supplying pull-ups for the shared bus, and generating a VCD waveform.
- `i2c.vcd` - Waveform output produced by the testbench.

## Requirements

- Icarus Verilog (`iverilog` and `vvp`)
- Optional: GTKWave or another VCD viewer

## Run the simulation

From the project directory, compile and run with:

```sh
iverilog -g2012 -s i2c_tb -o i2c_sim i2c_master.v i2c_slave.v i2c_tb.v
vvp i2c_sim
```

The testbench writes `i2c.vcd` to the current directory. Open it with GTKWave to inspect the bus and controller signals:

```sh
gtkwave i2c.vcd
```

The testbench runs a write followed by a read using slave address `89` and data value `36` (`0x24`). The master and slave share the same SDA and SCL nets; the testbench models their pull-ups.

## Notes

- Reset is active-low.
- The master generates SCL from the input clock using an internal divider. The resulting bus rate depends on the input clock and divider implementation.
- The testbench currently has no assertions that compare received data against expected values. A successful simulation run confirms that it compiled and reached `$finish`, not that every transfer result is correct.
- The RTL and testbench are intended as a learning example; verify protocol behavior and timing for your target before using the design in hardware.
