# VT100 FPGA emulation 

**Mixed language simulation of VT100 terminal**

**i8080 - i8228 - i8224 in verilog**

**VT100 PCB             in VHDL**

This project aims to recreate the VT100 terminal as close to the real hardware as possible. The real device has a lot of asychronous elements and a multitude of clocks, which have been followed as closely as possible, although not always appropriate for FPGA implementations. In a few places, the asynchronous devices have been substituted by synchronous one, clocked by the main clock. The current code is targeted to Xilinx devices, builds with Vivado and has been tested on a Nexys 4 DDR board. The only Xilinx specific features are the PLL and the MMCM, which could be changed for other FPGA architectures. 
