// SPDX-License-Identifier: MIT
// Test for the normaliz.dll proxy: with normaliz=n and the proxy in
// system32 (as the launcher sets it up), the process must load the proxy,
// not Wine's builtin, and its IdnToAscii must still work.
//
//   normaliz-test.exe     exit 0 on success
#include <windows.h>
#include <stdio.h>
#include <string.h>

typedef int(WINAPI *idn_fn)(DWORD, const WCHAR *, int, WCHAR *, int);

int main(void)
{
	HMODULE m = LoadLibraryW(L"normaliz.dll");
	if (!m) {
		fprintf(stderr, "normaliz-test: LoadLibrary failed (error %lu)\n", GetLastError());
		return 1;
	}
	// Wine marks its builtin DLLs in the DOS stub.
	const char *base = (const char *)m;
	if (memcmp(base + 0x40, "Wine builtin DLL", 16) == 0) {
		fprintf(stderr, "normaliz-test: got Wine's builtin normaliz.dll, not the proxy\n");
		return 1;
	}
	idn_fn to_ascii = (idn_fn)GetProcAddress(m, "IdnToAscii");
	idn_fn to_unicode = (idn_fn)GetProcAddress(m, "IdnToUnicode");
	if (!to_ascii || !to_unicode) {
		fprintf(stderr, "normaliz-test: IdnToAscii/IdnToUnicode not exported\n");
		return 1;
	}
	WCHAR out[64];
	int n = to_ascii(0, L"b\x00fc" L"cher.example", -1, out, 64);
	if (n <= 0 || lstrcmpW(out, L"xn--bcher-kva.example") != 0) {
		fprintf(stderr, "normaliz-test: IdnToAscii gave '%ls' (%d, error %lu)\n", out, n, GetLastError());
		return 1;
	}
	WCHAR back[64];
	n = to_unicode(0, out, -1, back, 64);
	if (n <= 0 || lstrcmpW(back, L"b\x00fc" L"cher.example") != 0) {
		fprintf(stderr, "normaliz-test: IdnToUnicode round trip failed (%d)\n", n);
		return 1;
	}
	printf("normaliz-test: ok (proxy loaded, IDN conversions pass through)\n");
	return 0;
}
