When running './create.sh', due  to a bug introduced in groff-1.22.4, man fvwm-crystal.apps
get screwed in the 'database structure' section.
For correct generation, you must use groff <= 1.22.3 or a fixed groff version:

On Gentoo, the groff package includes a patch (groff-1.23.0-man-unicode-fix.patch)
that restores ASCII rendering of ~:
https://browse.dgit.debian.org/groff.git/plain/debian/mandoc.local?id=d5394c68d70e6c5199b01d2522e094c8fd52e64e#1

On Debian, a mandoc.local file can be added to force ASCII rendering:
https://browse.dgit.debian.org/groff.git/plain/debian/mandoc.local?id=d5394c68d70e6c5199b01d2522e094c8fd52e64e#1
