# Evolis Pebble driver for macOS Apple Silicon

Open-source CUPS filter and PPD for the Evolis Pebble (USB `0x0f49:0x0100`).
The macOS `usb` backend talks to the printer: no kernel or DriverKit extension.

```text
PDF -> CUPS raster -> rastertopebble (arm64) -> CUPS usb backend -> Pebble
```

Most people should use the PebblePrint installer described in the [main README](../README.md).

## Status

Version 0.3.5. One colour calibration card was printed successfully on a Pebble
with a YMCKO ribbon (M1 Max, macOS 26.1). Other units, firmware versions and
ribbons are untested. `ColorModel=K` sends `Pr;kb` and needs a black ribbon; it
has not been validated on a card.

## Build and test

Nothing below opens USB, prints a card or consumes ribbon.

```sh
make all
make test
cupstestppd -W all cups/ppd/Evolis-Pebble-Monochrome.ppd
../scripts/build-driver-pkg.sh   # creates ../dist/PebbleDriver.pkg
```

## Print the calibration card

This consumes one CR80 card and one YMCKO ribbon set.

```sh
lp -d EVOLIS_Pebble -o ColorModel=YMCKO -o media=54.86x86.02mmRotated evolis-pebble-calibration-card.pdf
```

## Contents

- `tools/rastertopebble`: raster-to-Pebble filter
- `cups/ppd`: CR80, 300 dpi PPD
- `tools/pebble-usb-probe`: read-only USB discovery and status
- `tools/pebble-cli`, `Sources`: offline protocol encoder and simulator
- `packaging/scripts/postinstall`: creates the `EVOLIS_Pebble` queue
- `docs`: hardware and protocol notes

MIT licence, see [LICENSE](../LICENSE). Not affiliated with Evolis.
