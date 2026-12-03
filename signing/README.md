# Test-build signing key

`kok-test.keystore` signs every cloud **test** build (alias `androiddebugkey`, password `android`,
the usual Android debug convention). One fixed key means each new APK installs over the
previous one on the test phone instead of failing with INSTALL_FAILED_UPDATE_INCOMPATIBLE.

- It is a debug-grade key for sideloaded test builds only. Never use it for a store upload.
  The Play / App Store release key is separate and must live only in a repository secret.
- If a repository secret `ANDROID_TEST_KEYSTORE_B64` (base64 of a keystore with the same alias
  and password) is ever added, the build uses it instead of this file.
- Version: each cloud build sets versionCode = run number + 1 and versionName = 0.2.<run number>,
  so every build is newer than the last.
