// SPDX-License-Identifier: BSD-2-Clause-Patent
#pragma once
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif
void firefly_usb_host_start(void);
size_t firefly_usb_format(char *buf, size_t cap);
#ifdef __cplusplus
}
#endif
