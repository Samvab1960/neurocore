import sys

def main():
    if len(sys.argv) != 3:
        print("Usage: python3 bin_to_hex.py <input.bin> <output.hex>")
        sys.exit(1)

    with open(sys.argv[1], "rb") as f:
        data = f.read()

    rem = len(data) % 4
    if rem != 0:
        data += b"\x00" * (4 - rem)

    with open(sys.argv[2], "w") as out:
        for i in range(0, len(data), 4):
            word = int.from_bytes(data[i:i+4], byteorder="little")
            out.write(f"{word:08x}\n")

if __name__ == "__main__":
    main()
