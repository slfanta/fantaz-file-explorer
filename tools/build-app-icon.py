"""Build Windows/Lazarus-compatible icons from the transparent app artwork.

Requires Pillow. All sizes use uncompressed BGRA DIBs, including the 256px
image. Lazarus 4.x assumes DIB data for icon entries smaller than 256px;
PNG-compressed small entries accepted by Windows fail in TIcon.ReadStream.
"""

from pathlib import Path
import struct

from PIL import Image


ROOT = Path(__file__).resolve().parent.parent
SIZES = (16, 20, 24, 32, 40, 48, 64, 128, 256)


def icon_dib(image: Image.Image) -> bytes:
    width, height = image.size
    pixels = image.tobytes("raw", "BGRA", 0, -1)  # DIB rows are bottom-up.
    mask_stride = ((width + 31) // 32) * 4
    mask = bytearray(mask_stride * height)
    alpha = image.getchannel("A")
    for y in range(height):
        for x in range(width):
            if alpha.getpixel((x, height - 1 - y)) == 0:
                mask[y * mask_stride + x // 8] |= 0x80 >> (x % 8)
    header = struct.pack(
        "<IiiHHIIiiII", 40, width, height * 2, 1, 32, 0,
        len(pixels) + len(mask), 0, 0, 0, 0,
    )
    return header + pixels + mask


def main() -> None:
    source = Image.open(ROOT / "pixmaps/mainicon/cursor/doublecmd.png").convert("RGBA")
    directory = bytearray(struct.pack("<HHH", 0, 1, len(SIZES)))
    offset = 6 + 16 * len(SIZES)
    payloads = []
    for size in SIZES:
        image = source.resize((size, size), Image.Resampling.LANCZOS)
        payload = icon_dib(image)
        directory.extend(struct.pack(
            "<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(payload), offset,
        ))
        payloads.append(payload)
        offset += len(payload)
    output = ROOT / "src/doublecmd.ico"
    output.write_bytes(directory + b"".join(payloads))
    print(f"Wrote {output}: {len(SIZES)} uncompressed 32-bit images with alpha and AND masks.")


if __name__ == "__main__":
    main()
