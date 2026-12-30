// SPDX-License-Identifier: MIT
// Test for the icu.dll stand-in: loads it like Rex does (by name, with
// icu=n and the DLL in system32) and checks both functions.
//
//   icu-test.exe EXPECTED_ZONE     exit 0 on success
#include <windows.h>
#include <stdio.h>
#include <stdint.h>

typedef int32_t(__cdecl *default_tz_fn)(WCHAR *, int32_t, int *);
typedef int32_t(__cdecl *windows_id_fn)(const WCHAR *, int32_t, WCHAR *, int32_t, int *);

static int failures;

#define CHECK(cond, ...)                                                   \
	do {                                                                   \
		if (!(cond)) {                                                     \
			fprintf(stderr, "icu-test: FAIL %s: ", #cond);                \
			fprintf(stderr, __VA_ARGS__);                                  \
			fputc('\n', stderr);                                           \
			failures++;                                                    \
		}                                                                  \
	} while (0)

int main(int argc, char **argv)
{
	if (argc < 2) {
		fprintf(stderr, "usage: icu-test.exe EXPECTED_ZONE\n");
		return 2;
	}
	WCHAR expected[128];
	MultiByteToWideChar(CP_UTF8, 0, argv[1], -1, expected, 128);
	int32_t elen = lstrlenW(expected);

	HMODULE icu = LoadLibraryW(L"icu.dll");
	CHECK(icu != NULL, "LoadLibrary(icu.dll) error %lu", GetLastError());
	if (!icu) return 1;
	default_tz_fn get_default = (default_tz_fn)GetProcAddress(icu, "ucal_getDefaultTimeZone");
	windows_id_fn get_windows = (windows_id_fn)GetProcAddress(icu, "ucal_getWindowsTimeZoneID");
	CHECK(get_default && get_windows, "exports missing (built without --kill-at?)");
	if (!get_default || !get_windows) return 1;

	WCHAR buf[128];
	int ec = 0;
	int32_t n = get_default(buf, 128, &ec);
	CHECK(ec == 0 && n == elen && lstrcmpW(buf, expected) == 0, "zone '%ls' (%d), ec %d", buf, n, ec);

	ec = 0; // exactly full: not terminated warning
	n = get_default(buf, elen, &ec);
	CHECK(n == elen && ec == -124, "full buffer: n %d ec %d", n, ec);

	ec = 0; // too small: overflow, length still reported
	n = get_default(buf, 2, &ec);
	CHECK(n == elen && ec == 15, "small buffer: n %d ec %d", n, ec);

	ec = 15; // already failed: no-op
	n = get_default(buf, 128, &ec);
	CHECK(n == 0 && ec == 15, "failed status: n %d ec %d", n, ec);

	ec = 0;
	n = get_windows(expected, elen, buf, 128, &ec);
	CHECK(ec == 0 && n > 0 && n == lstrlenW(buf), "windows id '%ls' (%d) ec %d", buf, n, ec);

	if (failures) return 1;
	get_windows(expected, elen, buf, 128, &ec);
	printf("icu-test: ok (windows zone %ls)\n", buf);
	return 0;
}
