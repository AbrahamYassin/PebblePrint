# Architecture status

```text
macOS applications
  -> PDF / CUPS raster
  -> ARM64 rastertopebble filter (YMCKO experimental)
  -> CUPS usb backend
  -> Evolis Pebble
```

The system CUPS `usb` backend already discovers the printer. No custom USB
kernel extension, DriverKit extension, or libusb transport is planned unless a
later transport test demonstrates that CUPS cannot carry the native byte stream.

The missing legacy component is `rastertoevolis`. Its retained PPD requests
300 dpi RGB CUPS raster input, then that filter. The filter is absent from this
Mac; this project replaces it with a native ARM64 C implementation. One YMCKO
calibration card has since been printed successfully with version 0.3.5.
