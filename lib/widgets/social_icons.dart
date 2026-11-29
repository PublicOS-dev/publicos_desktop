// Social glyphs + names. This used to be a second, forked copy of the
// tables in `profile/record_button.dart`.
// Since there is one table, read
// from Core's fixed social list; this file only re-exports it so existing
// imports keep working.
export 'profile/record_button.dart'
    show socialIconForKey, socialGlyphForRecord, socialDisplayName, socialDisplayNames;
