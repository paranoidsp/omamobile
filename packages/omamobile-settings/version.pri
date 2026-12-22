# SPDX-License-Identifier: MIT
SETTINGS_VERSION = $$cat($$PWD/version, lines)
isEmpty(SETTINGS_VERSION): error(Missing Settings package version)
DEFINES += OMAMOBILE_SETTINGS_VERSION=\\\"$$SETTINGS_VERSION\\\"
# pkgver-pkgrel and the git commit, from the PKGBUILD's build() (empty in a plain bin/build)
SETTINGS_BUILD_ID = $$(OMAMOBILE_SETTINGS_BUILD_ID)
DEFINES += OMAMOBILE_SETTINGS_BUILD_ID=\\\"$$SETTINGS_BUILD_ID\\\"
