import datetime
import os
from pathlib import Path
import secrets
import subprocess
import tempfile
import unittest

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.hazmat.primitives.serialization import pkcs12
from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID
import configure


class CredentialChecks(unittest.TestCase):
    def test_android_alias_and_password(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "example.jks"
            password = secrets.token_hex(12)
            subprocess.run(["keytool", "-genkeypair", "-keyalg", "RSA", "-alias", "sample",
                            "-dname", "CN=Test Fixture", "-keystore", str(path),
                            "-storepass:env", "FIXTURE", "-keypass:env", "FIXTURE"],
                           check=True, env=dict(os.environ, FIXTURE=password), capture_output=True)
            self.assertEqual(64, len(configure.android(path, "sample", password, password)))
            with self.assertRaises(ValueError):
                configure.android(path, "wrong", password, password)
            with self.assertRaises(ValueError):
                configure.android(path, "sample", "invalid", password)

    def test_windows_checks(self):
        issuer = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        now = datetime.datetime.now(datetime.timezone.utc)
        name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "Test fixture")])
        ca = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "Temporary test issuer")])
        password = secrets.token_hex(12)
        def fixture(usage, end, self_signed=False):
            cert = (x509.CertificateBuilder().subject_name(name).issuer_name(name if self_signed else ca)
                    .public_key(key.public_key()).serial_number(x509.random_serial_number())
                    .not_valid_before(now - datetime.timedelta(days=3)).not_valid_after(end)
                    .add_extension(x509.ExtendedKeyUsage([usage]), critical=False)
                    .sign(key if self_signed else issuer, hashes.SHA256()))
            return pkcs12.serialize_key_and_certificates(
                b"fixture", key, cert, None, serialization.BestAvailableEncryption(password.encode()))
        valid = now + datetime.timedelta(days=1)
        signing = ExtendedKeyUsageOID.CODE_SIGNING
        self.assertEqual(len(configure.windows(fixture(signing, valid), password)), 40)
        for blob in [fixture(ExtendedKeyUsageOID.SERVER_AUTH, valid),
                     fixture(signing, now - datetime.timedelta(days=1)), fixture(signing, valid, True)]:
            with self.assertRaises(ValueError):
                configure.windows(blob, password)


if __name__ == "__main__":
    unittest.main()
