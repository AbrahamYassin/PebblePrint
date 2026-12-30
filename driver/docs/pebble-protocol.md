# Pebble protocol evidence

## Confirmed

- Transport discovery: CUPS exposes `usb://EVOLIS/Pebble?location=1140000`.
- USB descriptors: EVOLIS, VID `0x0F49`, PID `0x0100`, device release
  `0x0602`.
- Legacy PPD: `EVOLIS Pebble Card Printer CUPS 3.02` declares the filter
  `application/vnd.cups-raster 0 rastertoevolis`.
- Legacy raster geometry: 1016 x 648 pixels at 300 dpi. The documented
  wire frame is rotated to 648 x 1016 pixels, 81 bytes per row, or 82,296
  bytes for K/O and 411,480 bytes for a five-bit Y/M/C panel.
- Framing: documented New Pebble commands use ESC (`0x1B`) prefix, semicolon
  separators, and CR (`0x0D`) terminators.

## Commands

| Command | Purpose | Confidence | Evidence |
| --- | --- | --- | --- |
| `Rtp` | read printer model | documented | New Pebble Programming Guide A5013 |
| `Rsn` | read serial number | documented | New Pebble Programming Guide A5013 |
| `Rfv` | read firmware version | documented | New Pebble Programming Guide A5013 |
| `Pr;ymcko` | select five-panel colour ribbon | documented | New Pebble Programming Guide A5013 |
| `Ss` / `Sr` / `Se` | start, front side, end a sequence | documented | New Pebble Programming Guide A5013 |
| `Db;y/m/c;32;…` | download a five-bit colour panel | documented for New Pebble; used by the printed calibration card | New Pebble Programming Guide A5013 |
| `Db;k/o;2;…` | download a one-bit black/overlay panel | documented for New Pebble; used by the printed calibration card | New Pebble Programming Guide A5013 |

`pebble-usb-probe --identify` is intentionally limited to `Rtp` and `Rfv`.
It opens the standard USB Printer Class interface, sends those two documented
read-only queries, reads their replies, and closes the interface. It does not
move media or download an image.

The historical guide contains a numerical error: it states 676,992 pixels for
648 x 1016, and consequently lists larger panel byte counts. This project uses
the actual product, 658,368 pixels, which agrees with the 82,296-byte legacy
K stream already verified offline.
