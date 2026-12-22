"""MicroPython host for the fixed TT program-loading port (SPI mode 0)."""


def load_program(spi, cs, image, offset=0):
    """Write and verify raw instruction bytes; spi and output Pin cs are configured by caller."""
    if not image or offset < 0 or offset + len(image) > 2048:
        raise ValueError("image must fit the 2048-byte instruction SRAM")

    def exchange(command, payload):
        outgoing = bytes([command]) + payload
        incoming = bytearray(len(outgoing))
        cs.value(0)
        try:
            spi.write_readinto(outgoing, incoming)
        finally:
            cs.value(1)
        return incoming[1:]

    def wait_ready():
        for _ in range(1000):
            status = exchange(0x83, b"\x00")[0]
            if status & 2:
                raise OSError("SPI loader rejected an access")
            if status & 1:
                return
        raise OSError("SPI loader not ready; check core clock, reset and self-test")

    cs.value(1)
    if exchange(0xC0, bytes(3)) != b"PE\x01":
        raise OSError("unexpected SPI loader ID/version")
    exchange(0x03, b"\x02")
    wait_ready()
    address = bytes([offset & 255, offset >> 8])
    exchange(0x50, address)
    exchange(0x12, bytes(image))
    wait_ready()
    exchange(0x50, address)
    actual = exchange(0x92, bytes(2 * len(image)))[1::2]
    wait_ready()
    if actual != image:
        raise OSError("instruction SRAM verification failed")
    return len(image)
