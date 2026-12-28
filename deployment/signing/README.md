# Configure production signing

Run on a trusted computer with Python 3.10+, a Java 21 JDK and GitHub CLI signed in to an account allowed to set Actions secrets for pastemedia/SCHOOL-ERP. Keep all key files outside the checkout. Never send private keys or passwords through chat or issues.

Use the original Android app signing keystore for updates to an existing installation. A Play upload key can be different from the Play signing identity. Do not replace an established signing key. For a first standalone release, an authorized publisher can create a release identity using Android Studio’s Generate Signed Bundle or APK wizard. Back up the keystore and passwords separately before deployment.

Windows requires a valid CA-issued Authenticode code-signing certificate and private key in a password-protected PFX for this workflow. A public certificate alone cannot sign. For a hardware token or non-exportable cloud key, use the provider’s supported signing service instead of exporting its key. This workflow currently supports PFX only.

## Local setup in PowerShell

From the repository root, substitute the actual paths. The first run checks both files locally. The second asks for confirmation before replacing the repository signing secrets.

```powershell
gh auth status
py -m pip install "cryptography>=43,<51"
py deployment/signing/configure.py --android "D:\Keys\school.jks" --windows "D:\Keys\publisher.pfx"
py deployment/signing/configure.py --android "D:\Keys\school.jks" --windows "D:\Keys\publisher.pfx" --apply
```

Compare the displayed fingerprints against publisher records. Either option can be used alone. GitHub secret uploads are separate operations. Do not run a release until setup completes. If interrupted, repeat with the same inputs. No signing file is written to the checkout.

[Manage repository secrets](https://github.com/pastemedia/SCHOOL-ERP/settings/secrets/actions). The Android settings are ANDROID_KEYSTORE_BASE64, ANDROID_KEY_ALIAS, ANDROID_STORE_PASSWORD and ANDROID_KEY_PASSWORD. Windows uses WINDOWS_PFX_BASE64, WINDOWS_PFX_PASSWORD and WINDOWS_CERT_THUMBPRINT.

## Verify and publish

Run [Release](https://github.com/pastemedia/SCHOOL-ERP/actions/workflows/release.yml) on main with the tag blank for a validation build. Confirm the APK certificate SHA-256, Windows publisher, timestamp, package versions and checksums. Test upgrades from an installed production build on spare devices. A debug APK signed by another key cannot update in place. Protect outstanding work before switching builds. Use a new version tag when publishing.

## Self-signed distribution

The 1.13.1 self-signed packages use separate, persistent Windows and Android keys held offline. These keys do not grant public publisher trust. The standard Release workflow still requires configured repository credentials and a trusted Windows publisher. Never install a downloaded publisher certificate as a trusted root or turn off Windows protections. Confirm fingerprints through a trusted channel.

The manual Signing validation workflow uses a disposable Android build key. Only explicit offline staging on main places an intermediate APK in the existing unpublished 1.13.1 draft. Never distribute that intermediate file. The final APK is signed offline with the persistent Android key. The Windows input is the checksum-verified installer from pilot-1.13.1.

The Verify offline signatures workflow is specific to this version. It takes a public DER certificate, the SHA-256 hashes of both the original and signed files, and a base64 VCDIFF delta between the two. Generate the delta only from the public packages with xdelta3. Do not include private material. The workflow verifies both hashes and the signature before uploading the result. Compare the resulting GitHub asset digests with the offline files, remove the intermediate APK and confirm that only the final executables and public certificates remain before publishing.

Keep the private keys and passwords in separate protected backups. Android requires the same signing identity to update in place. Always sync offline work before replacing a debug installation. Test on spare devices with synthetic data first.
