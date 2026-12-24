#ifndef NDI_BRIDGE_H
#define NDI_BRIDGE_H
#include <stdint.h>
#include <stdbool.h>

// NDI by dynamic loading: no SDK needed to build. The runtime comes from
// NDI Tools or the NDI SDK.
// NDI is a registered trademark of Vizrt NDI AB.

/// Loads and initializes the runtime. Returns the path loaded, or NULL.
const char *ndi_load(void);
/// Names of the NDI sources on the network now (waits up to timeout_ms for
/// changes). Writes up to max names of 256 bytes each; returns the count.
int ndi_sources(char *names, int max, int timeout_ms);

void *ndi_recv_open(const char *source_name);
/// Waits up to timeout_ms for a video frame. On success fills in BGRA data,
/// size and stride, and a handle to release with ndi_recv_release.
bool ndi_recv_frame(void *recv, int timeout_ms, const uint8_t **data, int *width, int *height, int *stride, void **frame);
void ndi_recv_release(void *recv, void *frame);
void ndi_recv_close(void *recv);

void *ndi_send_open(const char *name);
void ndi_send_frame(void *send, const uint8_t *bgra, int width, int height, int stride, int fps_n, int fps_d, bool alpha);
/// As ndi_send_frame, with the frame's timecode given (100 ns units) rather than made up by NDI. NDI's own
/// timecodes step at the frame rate named, so a picture sent less often than that drifts behind the clock; a
/// receiver that plays by timecode (OBS's NDI source does) then shows it late.
void ndi_send_frame_at(void *send, const uint8_t *bgra, int width, int height, int stride, int fps_n, int fps_d, bool alpha, int64_t timecode);
/// The time now as an NDI timecode: 100 ns units since 1970.
int64_t ndi_now(void);
void ndi_send_close(void *send);
/// How many receivers are taking this sender's picture now (NDIlib_send_get_no_connections, from NDI's published
/// SDK). -1 when the runtime doesn't offer it.
int ndi_send_connections(void *send);
#endif
