#include <dns_sd.h>
#include <cups/cups.h>
#include <cups/raster.h>
#include <IOKit/ps/IOPowerSources.h>
#include <IOKit/ps/IOPSKeys.h>
static inline int rbOnAC(void) {
    CFTypeRef info = IOPSCopyPowerSourcesInfo();
    if (!info) return 0;
    CFStringRef source = IOPSGetProvidingPowerSourceType(info);
    int ac = source && CFEqual(source, CFSTR(kIOPSACPowerValue));
    CFRelease(info);
    return ac;
}
// Ask the local CUPS scheduler for this queue's capabilities, not the
// physical printer. A USB device can be asleep when sharing is enabled.
static inline ipp_t *rbPrinterAttributes(const char *name) {
    char uri[HTTP_MAX_URI];
    if (httpAssembleURIf(HTTP_URI_CODING_ALL, uri, sizeof(uri), "ipp", NULL,
                         "localhost", 0, "/printers/%s", name) != HTTP_URI_STATUS_OK)
        return NULL;
    ipp_t *req = ippNewRequest(IPP_OP_GET_PRINTER_ATTRIBUTES);
    if (!req) return NULL;
    const char *attrs[] = {"color-supported", "print-color-mode-supported", "print-color-mode-default",
                           "pages-per-minute", "pages-per-minute-color", "sides-supported"};
    ippAddString(req, IPP_TAG_OPERATION, IPP_TAG_URI, "printer-uri", NULL, uri);
    ippAddStrings(req, IPP_TAG_OPERATION, IPP_TAG_KEYWORD, "requested-attributes", sizeof(attrs) / sizeof(attrs[0]), NULL, attrs);
    ipp_t *result = cupsDoRequest(CUPS_HTTP_DEFAULT, req, "/");
    if (result && ippGetStatusCode(result) >= IPP_STATUS_ERROR_BAD_REQUEST) {
        ippDelete(result);
        return NULL;
    }
    return result;
}
static inline int rbJobState(const char *name, int id) {
    cups_job_t *jobs = NULL;
    int n = cupsGetJobs(&jobs, name, 1, CUPS_WHICHJOBS_ALL);
    int state = 0;
    for (int i = 0; i < n; ++i) if (jobs[i].id == id) state = jobs[i].state;
    if (jobs) cupsFreeJobs(n, jobs);
    return state;
}

#ifdef __OBJC__
#import <AppKit/NSView.h>
NSView * _Nullable RBGlassSurface(CGFloat radius);
#endif
