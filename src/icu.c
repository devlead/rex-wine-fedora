// SPDX-License-Identifier: MIT
// icu.dll stand-in for Rex for Windows under Fedora's Wine, which ships
// icuuc.dll/icuin.dll (forwarding to icu.dll) but not icu.dll itself.
// rexapp.exe imports only these two functions, to learn the time zone.
//
// ucal_getDefaultTimeZone returns the IANA zone from TZ (the launcher sets
// it from timedatectl), else Etc/UTC. ucal_getWindowsTimeZoneID returns the
// Windows key name of the local zone as Wine reports it.
#include <windows.h>
#include <stdint.h>

typedef WCHAR UChar;
typedef int UErrorCode;
#define U_ZERO_ERROR 0
#define U_BUFFER_OVERFLOW_ERROR 15
#define U_STRING_NOT_TERMINATED_WARNING (-124)
#define U_FAILURE(e) ((e) > U_ZERO_ERROR)

static int32_t put(const WCHAR *src, UChar *dst, int32_t cap, UErrorCode *ec)
{
	int32_t len = lstrlenW(src);
	if (len < cap) {
		memcpy(dst, src, (len + 1) * sizeof(WCHAR));
	} else if (len == cap) {
		memcpy(dst, src, len * sizeof(WCHAR));
		if (*ec == U_ZERO_ERROR) *ec = U_STRING_NOT_TERMINATED_WARNING;
	} else {
		*ec = U_BUFFER_OVERFLOW_ERROR;
	}
	return len;
}

__declspec(dllexport) int32_t __cdecl ucal_getDefaultTimeZone(UChar *result, int32_t cap, UErrorCode *ec)
{
	WCHAR tz[128];
	if (!ec || U_FAILURE(*ec)) return 0;
	DWORD n = GetEnvironmentVariableW(L"TZ", tz, ARRAYSIZE(tz));
	if (n == 0 || n >= ARRAYSIZE(tz)) lstrcpyW(tz, L"Etc/UTC");
	return put(tz[0] == L':' ? tz + 1 : tz, result, cap, ec);
}

__declspec(dllexport) int32_t __cdecl ucal_getWindowsTimeZoneID(const UChar *id, int32_t len,
	UChar *winid, int32_t cap, UErrorCode *ec)
{
	DYNAMIC_TIME_ZONE_INFORMATION dtzi;
	(void)id, (void)len;
	if (!ec || U_FAILURE(*ec)) return 0;
	if (GetDynamicTimeZoneInformation(&dtzi) == TIME_ZONE_ID_INVALID || !dtzi.TimeZoneKeyName[0])
		return put(L"UTC", winid, cap, ec);
	return put(dtzi.TimeZoneKeyName, winid, cap, ec);
}
