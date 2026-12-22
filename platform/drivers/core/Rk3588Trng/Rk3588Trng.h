// SPDX-License-Identifier: BSD-2-Clause-Patent
#pragma once
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif
void firefly_trng_start(void);
size_t firefly_trng_format(char *buf, size_t cap);
#ifdef __cplusplus
}
#endif
