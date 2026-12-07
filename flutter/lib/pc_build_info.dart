// PC Always build stamp. CI (pc-always-windows.yml) rewrites this file before
// building: the build number is the +N of "version: X.Y.Z+N" in
// flutter/pubspec.yaml (not GitHub's run number), the commit is the short
// commit hash. The values committed here are placeholders for builds that
// don't rewrite it.
const kPcBuildNumber = '0';
const kPcCommit = 'local';
