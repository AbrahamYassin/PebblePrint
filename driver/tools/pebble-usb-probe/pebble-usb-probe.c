#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/usb/IOUSBLib.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

enum {
    EVOLIS_VENDOR_ID = 0x0F49,
    PEBBLE_PRODUCT_ID = 0x0100,
};

static void print_response(const char *name, const unsigned char *buffer, UInt32 length) {
    printf("[PRINTER] %s response (%u bytes): ", name, (unsigned int)length);
    for (UInt32 index = 0; index < length; ++index) {
        unsigned char byte = buffer[index];
        if (byte >= 0x20 && byte <= 0x7e) {
            fputc(byte, stdout);
        } else {
            printf("\\x%02x", byte);
        }
    }
    fputc('\n', stdout);
}

static void query_printer(
    IOUSBInterfaceInterface **interface,
    UInt8 out_pipe,
    UInt8 in_pipe,
    const char *name,
    const unsigned char *command,
    UInt32 command_length
) {
    IOReturn result = (*interface)->WritePipeTO(interface, out_pipe, (void *)command, command_length, 1000, 2000);
    if (result != kIOReturnSuccess) {
        printf("[PRINTER] %s write failed (IOReturn 0x%08x)\n", name, result);
        return;
    }
    unsigned char response[256] = {0};
    UInt32 response_length = sizeof(response);
    result = (*interface)->ReadPipeTO(interface, in_pipe, response, &response_length, 1000, 2000);
    if (result != kIOReturnSuccess) {
        printf("[PRINTER] %s read failed (IOReturn 0x%08x)\n", name, result);
        return;
    }
    print_response(name, response, response_length);
}

static void read_printer_class_status(IOUSBInterfaceInterface **interface, UInt8 interface_number) {
    unsigned char device_id[1024] = {0};
    IOUSBDevRequestTO request = {
        .bmRequestType = USBmakebmRequestType(kUSBIn, kUSBClass, kUSBInterface),
        .bRequest = 0, /* USB Printer Class: GET_DEVICE_ID */
        .wValue = 0,
        .wIndex = interface_number,
        .wLength = sizeof(device_id),
        .pData = device_id,
        .noDataTimeout = 1000,
        .completionTimeout = 2000,
    };
    IOReturn result = (*interface)->ControlRequestTO(interface, 0, &request);
    if (result == kIOReturnSuccess && device_id[0] >= 2) {
        UInt16 length = ((UInt16)device_id[0] << 8) | device_id[1];
        if (length > sizeof(device_id)) {
            length = sizeof(device_id);
        }
        printf("[USB-PRINTER] IEEE 1284 Device ID: ");
        for (UInt16 index = 2; index < length; ++index) {
            unsigned char byte = device_id[index];
            fputc(byte >= 0x20 && byte <= 0x7e ? byte : '.', stdout);
        }
        fputc('\n', stdout);
    } else {
        printf("[USB-PRINTER] GET_DEVICE_ID failed or empty (IOReturn 0x%08x)\n", result);
    }

    unsigned char port_status = 0;
    request.bRequest = 1; /* USB Printer Class: GET_PORT_STATUS */
    request.wLength = 1;
    request.pData = &port_status;
    result = (*interface)->ControlRequestTO(interface, 0, &request);
    if (result == kIOReturnSuccess) {
        printf("[USB-PRINTER] Port status: 0x%02x (paper-empty=%s, selected=%s, not-error=%s)\n",
               port_status,
               (port_status & 0x20) ? "yes" : "no",
               (port_status & 0x10) ? "yes" : "no",
               (port_status & 0x08) ? "yes" : "no");
    } else {
        printf("[USB-PRINTER] GET_PORT_STATUS failed (IOReturn 0x%08x)\n", result);
    }
}

static void inspect_interface(io_service_t service, int open_interface, int identify, int usb_status) {
    IOCFPlugInInterface **plugin = NULL;
    IOUSBInterfaceInterface **interface = NULL;
    SInt32 score = 0;

    IOReturn result = IOCreatePlugInInterfaceForService(
        service,
        kIOUSBInterfaceUserClientTypeID,
        kIOCFPlugInInterfaceID,
        &plugin,
        &score
    );
    if (result != kIOReturnSuccess || plugin == NULL) {
        printf("[USB] Interface unavailable (IOReturn 0x%08x)\n", result);
        return;
    }

    HRESULT query = (*plugin)->QueryInterface(
        plugin,
        CFUUIDGetUUIDBytes(kIOUSBInterfaceInterfaceID),
        (LPVOID)&interface
    );
    (*plugin)->Release(plugin);
    if (query != S_OK || interface == NULL) {
        printf("[USB] Interface query failed (HRESULT 0x%08x)\n", (unsigned int)query);
        return;
    }

    UInt8 number = 0, alternate = 0, klass = 0, subclass = 0, protocol = 0, endpoints = 0;
    result = (*interface)->GetInterfaceNumber(interface, &number);
    result |= (*interface)->GetAlternateSetting(interface, &alternate);
    result |= (*interface)->GetInterfaceClass(interface, &klass);
    result |= (*interface)->GetInterfaceSubClass(interface, &subclass);
    result |= (*interface)->GetInterfaceProtocol(interface, &protocol);
    result |= (*interface)->GetNumEndpoints(interface, &endpoints);
    if (result != kIOReturnSuccess) {
        printf("[USB] Could not read interface descriptor (IOReturn 0x%08x)\n", result);
        (*interface)->Release(interface);
        return;
    }

    printf("[USB] Interface %u alt %u: class 0x%02x subclass 0x%02x protocol 0x%02x, %u endpoints\n",
           number, alternate, klass, subclass, protocol, endpoints);
    int opened = 0;
    if (open_interface) {
        result = (*interface)->USBInterfaceOpen(interface);
        if (result != kIOReturnSuccess) {
            printf("[USB] Interface open failed (IOReturn 0x%08x)\n", result);
        } else {
            opened = 1;
            puts("[USB] Interface opened for endpoint inspection only");
        }
    }
    UInt8 in_pipe = 0;
    UInt8 out_pipe = 0;
    for (UInt8 pipe = 1; pipe <= endpoints; ++pipe) {
        UInt8 direction = 0, endpoint = 0, transfer = 0, interval = 0;
        UInt16 max_packet = 0;
        result = (*interface)->GetPipeProperties(
            interface, pipe, &direction, &endpoint, &transfer, &max_packet, &interval
        );
        if (result == kIOReturnSuccess) {
            printf("[USB]   Pipe %u: endpoint 0x%02x %s, transfer %u, max packet %u, interval %u\n",
                   pipe, endpoint, direction == kUSBIn ? "IN" : "OUT", transfer, max_packet, interval);
            if (direction == kUSBIn) {
                in_pipe = pipe;
            } else {
                out_pipe = pipe;
            }
        } else {
            printf("[USB]   Pipe %u: unavailable (IOReturn 0x%08x)\n", pipe, result);
        }
    }
    if (identify && opened && in_pipe != 0 && out_pipe != 0) {
        static const unsigned char read_type[] = {0x1b, 'R', 't', 'p', 0x0d};
        static const unsigned char read_firmware[] = {0x1b, 'R', 'f', 'v', 0x0d};
        puts("[PRINTER] Sending documented read-only identification requests");
        query_printer(interface, out_pipe, in_pipe, "Model (Rtp)", read_type, sizeof(read_type));
        query_printer(interface, out_pipe, in_pipe, "Firmware (Rfv)", read_firmware, sizeof(read_firmware));
    } else if (identify && opened) {
        puts("[PRINTER] No bidirectional bulk pipe pair found; no query was sent");
    }
    if (usb_status && opened) {
        puts("[USB-PRINTER] Sending standard read-only USB Printer Class requests");
        read_printer_class_status(interface, number);
    }
    if (opened) {
        result = (*interface)->USBInterfaceClose(interface);
        printf("[USB] Interface closed (IOReturn 0x%08x)\n", result);
    }
    (*interface)->Release(interface);
}

int main(int argc, char **argv) {
    int open_interface = argc == 2 && strcmp(argv[1], "--open") == 0;
    int identify = argc == 2 && strcmp(argv[1], "--identify") == 0;
    int usb_status = argc == 2 && strcmp(argv[1], "--usb-status") == 0;
    if (identify || usb_status) {
        open_interface = 1;
    }
    if (argc > 1 && !open_interface && !identify && !usb_status) {
        fputs("Usage: pebble-usb-probe [--open | --identify | --usb-status]\n", stderr);
        return 64;
    }
    CFMutableDictionaryRef matching = IOServiceMatching(kIOUSBDeviceClassName);
    if (matching == NULL) {
        fputs("[USB] Could not create an IOKit matching dictionary\n", stderr);
        return 1;
    }

    io_iterator_t devices = IO_OBJECT_NULL;
    IOReturn result = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &devices);
    if (result != kIOReturnSuccess) {
        fprintf(stderr, "[USB] Device enumeration failed (IOReturn 0x%08x)\n", result);
        return 1;
    }

    int found = 0;
    io_service_t service;
    while ((service = IOIteratorNext(devices)) != IO_OBJECT_NULL) {
        IOCFPlugInInterface **plugin = NULL;
        IOUSBDeviceInterface **device = NULL;
        SInt32 score = 0;
        result = IOCreatePlugInInterfaceForService(
            service,
            kIOUSBDeviceUserClientTypeID,
            kIOCFPlugInInterfaceID,
            &plugin,
            &score
        );
        if (result != kIOReturnSuccess || plugin == NULL) {
            IOObjectRelease(service);
            continue;
        }
        HRESULT query = (*plugin)->QueryInterface(
            plugin,
            CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID),
            (LPVOID)&device
        );
        (*plugin)->Release(plugin);
        if (query != S_OK || device == NULL) {
            IOObjectRelease(service);
            continue;
        }

        UInt16 vendor = 0, product = 0, release = 0;
        (*device)->GetDeviceVendor(device, &vendor);
        (*device)->GetDeviceProduct(device, &product);
        (*device)->GetDeviceReleaseNumber(device, &release);
        if (vendor != EVOLIS_VENDOR_ID || product != PEBBLE_PRODUCT_ID) {
            (*device)->Release(device);
            IOObjectRelease(service);
            continue;
        }

        found = 1;
        printf("[USB] Evolis Pebble detected\n");
        printf("[USB] VID: 0x%04x\n[USB] PID: 0x%04x\n[USB] bcdDevice: 0x%04x\n",
               vendor, product, release);

        IOUSBFindInterfaceRequest request = {
            kIOUSBFindInterfaceDontCare,
            kIOUSBFindInterfaceDontCare,
            kIOUSBFindInterfaceDontCare,
            kIOUSBFindInterfaceDontCare,
        };
        io_iterator_t interfaces = IO_OBJECT_NULL;
        result = (*device)->CreateInterfaceIterator(device, &request, &interfaces);
        if (result == kIOReturnSuccess) {
            io_service_t interface_service;
            while ((interface_service = IOIteratorNext(interfaces)) != IO_OBJECT_NULL) {
                inspect_interface(interface_service, open_interface, identify, usb_status);
                IOObjectRelease(interface_service);
            }
            IOObjectRelease(interfaces);
        } else {
            printf("[USB] Interface enumeration failed (IOReturn 0x%08x)\n", result);
        }

        (*device)->Release(device);
        IOObjectRelease(service);
        break;
    }
    IOObjectRelease(devices);

    if (!found) {
        fputs("[USB] Evolis Pebble (0x0f49:0x0100) not detected\n", stderr);
        return 2;
    }
    if (identify || usb_status) {
        puts("[USB] Probe complete. The interface was closed after read-only identification.");
    } else if (open_interface) {
        puts("[USB] Probe complete. The interface was closed; no data was sent.");
    } else {
        puts("[USB] Probe complete. No interface was opened and no data was sent.");
    }
    return 0;
}
