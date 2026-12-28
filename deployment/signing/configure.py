"""Validate existing release credentials locally. Upload only with --apply."""
import argparse
import base64
import datetime
import getpass
import os
from pathlib import Path
import subprocess
import sys

from cryptography import x509
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.serialization import pkcs12
from cryptography.x509.oid import ExtendedKeyUsageOID

REPO = "pastemedia/SCHOOL-ERP"


def validate_certificate(cert, windows=False):
    now = datetime.datetime.now(datetime.timezone.utc)
    if not cert.not_valid_before_utc <= now < cert.not_valid_after_utc:
        raise ValueError("Certificate outside its validity period")
    if windows:
        if cert.issuer == cert.subject:
            raise ValueError("Windows needs an issued publisher certificate")
        usage = cert.extensions.get_extension_for_class(x509.ExtendedKeyUsage).value
        if ExtendedKeyUsageOID.CODE_SIGNING not in usage:
            raise ValueError("Windows certificate lacks code signing usage")
    elif "android debug" in cert.subject.rfc4514_string().lower():
        raise ValueError("Android debug certificates cannot sign production releases")


def android(path, alias, store, password):
    args = ["-keystore", str(path), "-alias", alias, "-storepass:env", "STORE"]
    env = dict(os.environ, STORE=store, ENTRY=password)
    def run(*options):
        result = subprocess.run(["keytool", *options, *args], env=env,
                                stdin=subprocess.DEVNULL, capture_output=True)
        if result.returncode:
            raise ValueError("Check the Android keystore, alias and passwords")
        return result.stdout
    run("-certreq", "-keypass:env", "ENTRY")
    cert = x509.load_der_x509_certificate(run("-exportcert"))
    validate_certificate(cert)
    return cert.fingerprint(hashes.SHA256()).hex()


def windows(blob, password):
    key, cert, _ = pkcs12.load_key_and_certificates(blob, password.encode())
    if key is None or cert is None:
        raise ValueError("PFX needs the private key and leaf certificate")
    validate_certificate(cert, windows=True)
    return cert.fingerprint(hashes.SHA1()).hex().upper()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--android", type=Path)
    parser.add_argument("--windows", type=Path)
    parser.add_argument("--apply", action="store_true")
    opt = parser.parse_args()
    if not opt.android and not opt.windows:
        parser.error("Supply --android <keystore> and/or --windows <publisher.pfx>")
    if not sys.stdin.isatty():
        parser.error("Run from an interactive terminal for hidden password entry")
    secrets = {}
    if opt.android:
        alias = input("Android release alias: ").strip()
        store = getpass.getpass("Keystore password: ")
        password = getpass.getpass("Key password (Enter for same): ") or store
        fingerprint = android(opt.android, alias, store, password)
        print("Android SHA-256", fingerprint)
        secrets.update(ANDROID_KEYSTORE_BASE64=base64.b64encode(opt.android.read_bytes()).decode(),
                       ANDROID_KEY_ALIAS=alias, ANDROID_STORE_PASSWORD=store, ANDROID_KEY_PASSWORD=password)
    if opt.windows:
        blob = opt.windows.read_bytes()
        password = getpass.getpass("Windows PFX password: ")
        thumb = windows(blob, password)
        print("Windows thumbprint", thumb)
        secrets.update(WINDOWS_PFX_BASE64=base64.b64encode(blob).decode(),
                       WINDOWS_PFX_PASSWORD=password, WINDOWS_CERT_THUMBPRINT=thumb)
    if any(not v or len(v.encode()) > 48*1024 for v in secrets.values()):
        raise ValueError("Each credential must be nonempty and within the GitHub 48 KB limit")
    if not opt.apply:
        print("Local validation only. No secrets uploaded.")
        return
    print("Verify the fingerprints against your publisher records.")
    if input(f"Type {REPO} to replace the selected signing secrets: ") != REPO:
        return
    for name, value in secrets.items():
        subprocess.run(["gh", "secret", "set", name, "--repo", REPO],
                       input=value.encode(), check=True)
    print("Configured", len(secrets), "secrets. Run the Release workflow to verify trust and packaging.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, x509.ExtensionNotFound, subprocess.CalledProcessError) as exc:
        sys.exit(f"Setup stopped ({type(exc).__name__}). Check local tools, credentials and repository access. Re-run after any partial upload.")
