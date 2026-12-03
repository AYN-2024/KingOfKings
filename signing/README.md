# Test-build signing key

The repository never holds keys (see .gitignore), so the fixed key must come from the
repository secret `ANDROID_TEST_KEYSTORE_B64`. Until that secret exists, each cloud build signs
with a throwaway key, and the phone needs the old app removed before a new build installs.

The fixed key signs every cloud **test** build (alias `androiddebugkey`, password `android`,
the usual Android debug convention). One fixed key means each new APK installs over the
previous one on the test phone instead of failing with INSTALL_FAILED_UPDATE_INCOMPATIBLE.

- It is a debug-grade key for sideloaded test builds only. Never use it for a store upload.
  The Play / App Store release key is separate and must live only in a repository secret.
- The secret holds the base64 of a keystore with that alias and password.
- Version: each cloud build sets versionCode = run number + 1 and versionName = 0.2.<run number>,
  so every build is newer than the last.
