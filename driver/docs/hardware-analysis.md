# Evolis Pebble hardware analysis

## Local evidence

| Item | Confirmed value |
| --- | --- |
| macOS host | Apple Silicon M1 Max, arm64, macOS 26.1 |
| CUPS URI | `usb://EVOLIS/Pebble?location=1140000` |
| USB vendor/product | EVOLIS Pebble, `0x0f49:0x0100` |
| USB release | `0x0602` |
| Interface | USB Printer Class `0x07`, subclass `0x01`, protocol `0x02` |
| endpoints | bulk IN `0x01`, bulk OUT `0x02`, 64-byte packets |
| standard USB status | `0x18`: selected and no error; no paper-empty flag |
| installed ribbon | YMCKO |

macOS CUPS discovers and addresses the printer through its standard `usb`
backend. Therefore the intended architecture is:

```text
PDF / PNG / JPEG -> CUPS raster -> rastertopebble (ARM64) -> CUPS usb backend -> Pebble
```

No custom USB driver, kernel extension, or DriverKit extension is needed for
this path.

## Native raster geometry

The retained legacy PPD requests a CR80 page at 300 dpi: 1016 x 648 pixels.
The Pebble protocol downloads the rotated native raster: 648 x 1016 pixels.

| Panel type | Pixel depth | Calculated bytes |
| --- | ---: | ---: |
| K or O | 1 bit | 82,296 |
| Y, M, or C | 5 bits | 411,480 |

The programming guide has two arithmetic typos: it prints 676,992 pixels and
therefore 84,624 K-panel bytes / 423,120 colour-panel bytes. The actual product
of 648 x 1016 is 658,368 pixels. The implementation uses the arithmetic and
matches the existing offline K encoder's 82,296-byte frame.

## YMCKO stream emitted by the filter

For the default colour mode, the filter emits:

```text
ESC Pr;ymcko CR
ESC Pmi;F CR
ESC Ss CR
ESC Sr CR
ESC Db;y;32;<411480 bytes> CR
ESC Db;m;32;<411480 bytes> CR
ESC Db;c;32;<411480 bytes> CR
ESC Db;k;2;<82296 bytes> CR
ESC Db;o;2;<82296 bytes> CR
ESC Se CR
```

The colour panels are derived from RGB with subtractive conversion: yellow
from blue, magenta from green, cyan from red. The K plane is currently clear;
dark pixels are rendered by CMY dye, avoiding an unvalidated black-resin
under-colour-removal algorithm. The O plane is filled to request the overlay
across the card.

## Validation

The guide does not specify the 5-bit bit order or the overlay bit polarity. The
implementation uses MSB-first packing and overlay bit value `1`. One YMCKO
calibration card was printed successfully with these choices (version 0.3.5).
