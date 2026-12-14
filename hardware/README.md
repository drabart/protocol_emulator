# hardware

Notes and design files for test hardware go here.

Planned items:

- MII or RGMII Ethernet PHY Pmod. MII (2.5 MHz at 10M) is easier for TT than
  RMII (50 MHz reference clock), though LAN8720 RMII modules are cheap.
- Low-speed USB breakout: series resistors, 1.5 kOhm pull-up on D-, ESD.
- CAN transceiver Pmod (3.3 V, for example SN65HVD230).
- PS/2 level shifter or open-drain buffer.
- JTAG/SWD adapter wiring.
- Pmod pinouts and board constraints.

Board notes:

- PYNQ-Z2 Pmods are 3.3 V, 200 Ohm series, not 5 V tolerant.
- RK-ZYNQ7100-F has a PL RTL8211F-CG Ethernet PHY on RGMII.
- RK-ZYNQ7100-F USB3320 is on the PS USB, not the PL.

Current status: no hardware files yet.