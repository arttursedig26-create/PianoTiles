# Android build notes

The GitHub Actions workflow uses the Android SDK preinstalled on the Ubuntu runner, installs platform-tools, Android 34 and build-tools 34.0.0, downloads Godot 4.3 plus its Android export templates, then exports a debug APK. The APK is uploaded as the `PianoTiles-Android-APK` artifact.

This is a debug/test APK. Do not use the generated debug keystore for a public release.