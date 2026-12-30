# The helpers are Windows PE files built with mingw: nothing for debuginfo.
%global debug_package %{nil}

Name:           rex-wine
Version:        0.1.0
Release:        1%{?dist}
Summary:        Run the Rex for Windows client under Wine, using the native Linux Rex server
License:        MIT
URL:            https://github.com/devlead/rex-wine-fedora
Source0:        %{url}/archive/v%{version}/%{name}-fedora-%{version}.tar.gz

ExclusiveArch:  x86_64

BuildRequires:  make
BuildRequires:  sed
BuildRequires:  mingw64-gcc
BuildRequires:  desktop-file-utils
BuildRequires:  ShellCheck

Requires:       wine-core >= 11.23
Requires:       wine-common
Requires:       wine-dxvk
Requires:       wine-dxvk-dxgi
Requires:       bash
Requires:       coreutils
Requires:       file
Requires:       fontconfig
Requires:       gawk
Requires:       grep
Requires:       icoutils
Requires:       jq
Requires:       procps-ng
Requires:       util-linux
Requires:       rsms-inter-vf-fonts
Requires:       cascadia-mono-fonts
Requires:       google-noto-sans-symbols-2-fonts
Requires:       google-noto-emoji-fonts
Requires:       gdouros-symbola-fonts
Recommends:     wine
Recommends:     vulkan-tools

%description
rex-wine runs Superlogical's Rex for Windows client (rexapp.exe, not
included) under Fedora's Wine and connects it to the native Linux Rex
server on the same machine, through a small bridge from the named pipe the
app expects to the server's Unix socket. It also provides the pieces Fedora's
Wine lacks for Rex (an icu.dll stand-in, fonts) and commands to install the
app and import settings and saved hosts from a Windows client.

The Linux Rex server (the rex package from Superlogical) must be installed
separately.

%prep
%autosetup -n %{name}-fedora-%{version}

%build
%make_build PREFIX=%{_prefix} LIBDIR=%{_libdir} DATADIR=%{_datadir} CFLAGS="-O2 -Wall -Werror"

%install
%make_install PREFIX=%{_prefix} LIBDIR=%{_libdir} DATADIR=%{_datadir} BINDIR=%{_bindir}

%check
shellcheck bin/rex-wine
desktop-file-validate %{buildroot}%{_datadir}/applications/rex-wine.desktop
%{buildroot}%{_bindir}/rex-wine --version

%files
%license LICENSE THIRD_PARTY.md
%doc README.md
%{_bindir}/rex-wine
%{_libdir}/rex-wine/
%{_datadir}/rex-wine/
%{_datadir}/applications/rex-wine.desktop

%changelog
* Wed Dec 30 2026 Mattias Karlsson <matkar@wcom.se> - 0.1.0-1
- Initial package
