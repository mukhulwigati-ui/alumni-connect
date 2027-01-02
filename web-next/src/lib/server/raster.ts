// Typed mirror of the existing media Worker raster validator; parity tests verify both.
function validSize(width:number, height:number) {
  return width > 0 && height > 0 && width <= 4096 && height <= 4096;
}

function jpegSize(bytes:Uint8Array, view:DataView) {
  for (let offset = 2; offset + 4 <= bytes.length;) {
    if (bytes[offset++] !== 255) return false;
    while (bytes[offset] === 255) offset++;
    const marker = bytes[offset++];
    if (marker === 218 || marker === 217 || offset + 2 > bytes.length) return false;
    const length = view.getUint16(offset);
    if (length < 2 || offset + length > bytes.length) return false;
    if ([192, 193, 194].includes(marker)) {
      return length >= 8 && validSize(view.getUint16(offset + 5), view.getUint16(offset + 3));
    }
    offset += length;
  }
  return false;
}

export function validRaster(bytes:Uint8Array, type:string) {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const match = (offset:number, signature:number[]) => signature.every((value, index) => bytes[offset + index] === value);
  switch (type) {
    case 'image/jpeg':
      return bytes.length > 4 && match(0, [0xff, 0xd8, 0xff]) &&
        match(bytes.length - 2, [0xff, 0xd9]) && jpegSize(bytes, view);
    case 'image/png':
      return bytes.length >= 45 && match(0, [137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82])
        && match(bytes.length - 12, [0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130])
        && validSize(view.getUint32(16), view.getUint32(20));
    case 'image/webp': {
      if (bytes.length < 30 || !match(0, [82, 73, 70, 70]) || !match(8, [87, 69, 66, 80]) ||
          view.getUint32(4, true) !== bytes.length - 8) return false;
      if (match(12, [86, 80, 56, 32]) && match(23, [157, 1, 42])) {
        return validSize(view.getUint16(26, true) & 16383, view.getUint16(28, true) & 16383);
      }
      if (match(12, [86, 80, 56, 76]) && bytes[20] === 47) {
        const dimensions = view.getUint32(21, true);
        return validSize(1 + (dimensions & 16383), 1 + ((dimensions >>> 14) & 16383));
      }
      if (match(12, [86, 80, 56, 88]) && (bytes[20] & 2) === 0) {
        const dimension = (offset:number) => 1 + bytes[offset] + bytes[offset + 1] * 256 + bytes[offset + 2] * 65536;
        return validSize(dimension(24), dimension(27));
      }
      return false;
    }
    default:
      return false;
  }
}

