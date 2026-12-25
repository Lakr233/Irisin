#!/bin/sh
# Copies the resource bundles of the packages linked into IrisinKit into the
# framework itself. Xcode puts them in the app that embeds it, which an app
# with only the built framework never gets, and a package that does not find
# its bundle stops the process.
#
# A build phase of the IrisinKit target; every path comes from Xcode.
set -eu

destination="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
for name in AlertController_AlertController Litext_Litext SDWebImage_SDWebImage SnapKit_SnapKit; do
	source="$BUILT_PRODUCTS_DIR/$name.bundle"
	if [ ! -d "$source" ]; then
		echo "error: $name.bundle was not built; the list in $0 is out of date" >&2
		exit 1
	fi
	/usr/bin/rsync -a --delete "$source/" "$destination/$name.bundle/"
done
