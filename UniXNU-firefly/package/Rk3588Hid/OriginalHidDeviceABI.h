// Auto-generated 24H241 IOHIDDevice ABI header (334 vtable slots, sizeof=0xd0)
#pragma once
#include <IOKit/IOService.h>
#include <IOKit/IOMemoryDescriptor.h>
#include <libkern/c++/OSNumber.h>
#include <libkern/c++/OSString.h>

enum IOHIDReportType : uint32_t { kIOHIDReportTypeInput = 0, kIOHIDReportTypeOutput = 1, kIOHIDReportTypeFeature = 2 };

class IOHIDDevice : public IOService {
    OSDeclareAbstractStructors(IOHIDDevice)
protected:
    uint8_t _hidReserved[0xd0 - sizeof(IOService)];
public:
    kern_return_t Dispatch(const IORPC rpc) override;
    void free() override;
    bool init(OSDictionary *properties = nullptr) override;
    bool setProperty(const OSSymbol *aKey, OSObject *anObject) override;
    bool willTerminate(IOService *provider, IOOptionBits options) override;
    IOReturn configureReport(IOReportChannelList *channels, IOReportConfigureAction action, void *result, void *destination) override;
    IOReturn updateReport(IOReportChannelList *channels, IOReportUpdateAction action, void *result, void *destination) override;
    bool start(IOService *provider) override;
    void stop(IOService *provider) override;
    bool handleOpen(IOService *forClient, IOOptionBits options, void *arg) override;
    void handleClose(IOService *forClient, IOOptionBits options) override;
    bool handleIsOpen(const IOService *forClient) const override;
    bool matchPropertyTable(OSDictionary *table, SInt32 *score) override;
    IOReturn message(UInt32 type, IOService *provider, void *argument = nullptr) override;
    IOReturn newUserClient(task_t owningTask, void *securityID, UInt32 type, OSDictionary *properties, IOUserClient **handler) override;
    virtual bool handleStart(IOService *provider);
    virtual void handleStop(IOService *provider);
    virtual bool publishProperties(IOService *provider);
    virtual OSString *newTransportString() const;
    virtual OSString *newManufacturerString() const;
    virtual OSString *newProductString() const;
    virtual OSNumber *newVendorIDNumber() const;
    virtual OSNumber *newProductIDNumber() const;
    virtual OSNumber *newVersionNumber() const;
    virtual OSNumber *newSerialNumber() const;
    virtual OSNumber *newPrimaryUsageNumber() const;
    virtual OSNumber *newPrimaryUsagePageNumber() const;
    virtual IOReturn newReportDescriptor(IOMemoryDescriptor **descriptor) const = 0;
    virtual IOReturn handleReport(IOMemoryDescriptor *report, IOHIDReportType reportType = kIOHIDReportTypeInput, IOOptionBits options = 0);
    virtual void opaque286();
    virtual void opaque287();
    virtual void opaque288();
    virtual void opaque289();
    virtual void opaque290();
    virtual void opaque291();
    virtual void opaque292();
    virtual void opaque293();
    virtual void opaque294();
    virtual void opaque295();
    virtual void opaque296();
    virtual void opaque297();
    virtual void opaque298();
    virtual void opaque299();
    virtual void opaque300();
    virtual void opaque301();
    virtual void opaque302();
    virtual void opaque303();
    virtual void opaque304();
    virtual void opaque305();
    virtual void opaque306();
    virtual void opaque307();
    virtual void opaque308();
    virtual void opaque309();
    virtual void opaque310();
    virtual void opaque311();
    virtual void opaque312();
    virtual void opaque313();
    virtual void opaque314();
    virtual void opaque315();
    virtual void opaque316();
    virtual void opaque317();
    virtual void opaque318();
    virtual void opaque319();
    virtual void opaque320();
    virtual void opaque321();
    virtual void opaque322();
    virtual void opaque323();
    virtual void opaque324();
    virtual void opaque325();
    virtual void opaque326();
    virtual void opaque327();
    virtual void opaque328();
    virtual void opaque329();
    virtual void opaque330();
    virtual void opaque331();
    virtual void opaque332();
    virtual void opaque333();
};
static_assert(sizeof(IOHIDDevice) == 0xd0, "IOHIDDevice size mismatch");
