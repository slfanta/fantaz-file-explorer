// Fantaz File Explorer. GPL-2.0-or-later.
#pragma once
#include <windows.h>
#include <shellapi.h>
#include <string>

const wchar_t* DiskImageClass(const std::wstring& path);
bool MountDiskImage(const std::wstring& path);
