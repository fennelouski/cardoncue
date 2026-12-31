# CardOnCue localization

[Apple’s App Store localization list](https://developer.apple.com/help/app-store-connect/reference/app-information/app-store-localizations/) defines the release matrix. [apple-locales.json](apple-locales.json) maps the 50 store codes to their bundle folders. Apple platforms can load many more language and region combinations than App Store Connect accepts for metadata.

[store.json](store.json) holds local drafts. Each record has the shared name, subtitle and privacy policy URL, then per-platform descriptions, promotional text, keywords and links. Use the iOS text for the iPhone and iPad app with paired Watch and Share. Mac and visionOS have separate versions. Recheck the signed products, links and localized images before submission. Initial releases omit update notes.

## Source and checks

The prepared UTF-8 tables in `CardOnCue/*.lproj` are the native source of truth. The five targets use one Localizable variant group. Only the host uses the InfoPlist group. Each target checks its declared local inputs before compilation. Keep both variant groups, the file list and XcodeGen configuration aligned. The old JSON seed files are historical. Their generation and project sync entry points now verify the current files without writing translations or inserting fallback text.

Run these checks from the project root on a Mac.

```sh
python3 -B scripts/localization_audit.py
python3 -B scripts/test_localization_audit.py
python3 -B scripts/check-camera-permission-copy.py
SRCROOT="$PWD" /bin/sh scripts/check-prepared-localizations.sh
plutil -lint CardOnCue/*.lproj/*.strings
```

To check for source changes with Xcode and a previously built Watch dependency, set `WATCH_MODULES` to the directory containing `QRCodeGenerator.swiftmodule` and run the following command.

```sh
python3 -B scripts/check-release-strings.py --watch-modules "$WATCH_MODULES"
```

[release-keys.json](release-keys.json) records each target’s Swift-extracted keys and named lookups, including the two dynamic feedback responses. Source filenames identify an occurrence of each key. Review the lists when adding a string or dynamic lookup. Preserve format arguments, including the two numeric arguments in photo progress. Use localized number, duration, relative date and measurement formatters. Counts use standalone translated labels and formatted values. [invariant-terms.json](invariant-terms.json) allows reviewed shared spellings such as product names, symbols and cognates. A star denotes a value common to every required locale.

The audit checks the 50 store locales and English development resources. It also lists the pre-existing partial native languages outside this matrix. Pass `--report <path>` to export their missing keys. No translation service, API key, account or upload is used by these checks.
