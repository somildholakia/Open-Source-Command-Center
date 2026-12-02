# Bundled typefaces

Inter, JetBrains Mono and Space Grotesk are redistributed unmodified under the
SIL Open Font License 1.1. The license files are included with the application
and registered with Flutter's license registry. The twelve regular upright
400/500/600/700 font files are the byte-for-byte assets previously selected by
the project's locked `google_fonts 6.3.3` dependency.

Every entry in `SHA256SUMS` is also published by that package's upstream font
metadata. Each exact static file can be downloaded as
`https://fonts.gstatic.com/s/a/<sha256>.ttf`. Assets are verified at build
time. The license files come from Google Fonts repository commit
`38f49ace70adb7c6cfa5953562eba3fd59a01cb7`, under `ofl/inter`,
`ofl/jetbrainsmono` and `ofl/spacegrotesk`. No font download is required
at app startup.
