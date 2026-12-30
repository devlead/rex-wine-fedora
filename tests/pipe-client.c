// SPDX-License-Identifier: MIT
// Test client for rex-bridge.exe: connects to \\.\pipe\rex-<user SID> the
// way Rex for Windows does, sends SIZE bytes of a pattern while reading,
// and checks that the (echoing) server behind the bridge returns them all.
//
//   pipe-client.exe [SIZE]     exit 0 on success
#include <windows.h>
#include <sddl.h>
#include <stdio.h>
#include <stdlib.h>

#define CHUNK 65536

static HANDLE pipe;
static size_t total;

static BOOL io(BOOL write, void *buf, DWORD len, DWORD *done)
{
	OVERLAPPED o = {0};
	o.hEvent = CreateEventW(NULL, TRUE, FALSE, NULL);
	BOOL ok = write ? WriteFile(pipe, buf, len, NULL, &o) : ReadFile(pipe, buf, len, NULL, &o);
	if (!ok && GetLastError() == ERROR_IO_PENDING) ok = TRUE;
	if (ok) ok = GetOverlappedResult(pipe, &o, done, TRUE);
	CloseHandle(o.hEvent);
	return ok;
}

static unsigned char pattern(size_t i) { return (unsigned char)(i * 131 + (i >> 9)); }

static DWORD WINAPI writer(LPVOID arg)
{
	(void)arg;
	static unsigned char buf[CHUNK];
	for (size_t off = 0; off < total;) {
		DWORD n = (DWORD)(total - off < CHUNK ? total - off : CHUNK), w;
		for (DWORD i = 0; i < n; i++) buf[i] = pattern(off + i);
		if (!io(TRUE, buf, n, &w) || w == 0) {
			fprintf(stderr, "pipe-client: write failed at %zu (error %lu)\n", off, GetLastError());
			return 1;
		}
		off += w;
	}
	return 0;
}

int main(int argc, char **argv)
{
	total = argc > 1 ? strtoul(argv[1], NULL, 10) : 1 << 20;

	HANDLE tok;
	BYTE info[256];
	DWORD len;
	LPWSTR sid;
	if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &tok) ||
		!GetTokenInformation(tok, TokenUser, info, sizeof info, &len) ||
		!ConvertSidToStringSidW(((TOKEN_USER *)info)->User.Sid, &sid)) {
		fprintf(stderr, "pipe-client: can't read the user SID\n");
		return 2;
	}
	wchar_t name[256];
	_snwprintf(name, 256, L"\\\\.\\pipe\\rex-%ls", sid);

	if (!WaitNamedPipeW(name, 10000)) {
		fprintf(stderr, "pipe-client: no pipe %ls (error %lu)\n", name, GetLastError());
		return 1;
	}
	pipe = CreateFileW(name, GENERIC_READ | GENERIC_WRITE, 0, NULL, OPEN_EXISTING,
		FILE_FLAG_OVERLAPPED, NULL);
	if (pipe == INVALID_HANDLE_VALUE) {
		fprintf(stderr, "pipe-client: can't open %ls (error %lu)\n", name, GetLastError());
		return 1;
	}

	HANDLE t = CreateThread(NULL, 0, writer, NULL, 0, NULL);
	static unsigned char buf[CHUNK];
	size_t got = 0;
	while (got < total) {
		DWORD n;
		if (!io(FALSE, buf, CHUNK, &n) || n == 0) {
			fprintf(stderr, "pipe-client: read failed after %zu of %zu bytes (error %lu)\n",
				got, total, GetLastError());
			return 1;
		}
		for (DWORD i = 0; i < n; i++) {
			if (buf[i] != pattern(got + i)) {
				fprintf(stderr, "pipe-client: byte %zu differs\n", got + i);
				return 1;
			}
		}
		got += n;
	}
	DWORD code = 1;
	WaitForSingleObject(t, 10000);
	GetExitCodeThread(t, &code);
	CloseHandle(pipe);
	if (code != 0) return 1;
	printf("pipe-client: %zu bytes echoed through %ls\n", got, name);
	return 0;
}
