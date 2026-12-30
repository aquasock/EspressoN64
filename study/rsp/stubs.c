// SPDX-License-Identifier: GPL-3.0-or-later
#include "hle_external.h"
void HleVerboseMessage(void* u, const char* m, ...) {} void HleInfoMessage(void* u, const char* m, ...) {} void HleErrorMessage(void* u, const char* m, ...) {}
int hle_warned; void HleWarnMessage(void* u, const char* m, ...) { hle_warned++; }
void HleCheckInterrupts(void* u) {} void HleProcessDlistList(void* u) {} void HleProcessAlistList(void* u) {} void HleProcessRdpList(void* u) {} void HleShowCFB(void* u) {} int HleForwardTask(void* u) { return 1; }
