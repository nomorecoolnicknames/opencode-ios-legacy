#ifndef OC9_ARCHIVE_H
#define OC9_ARCHIVE_H
// Store a flat .app bundle in an IPA. The build always supplies its own
// executable, Info.plist and optional top-level resources.
int OC9Archive(const char *app, const char *destination);
#endif
