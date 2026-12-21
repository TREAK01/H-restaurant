"""Issue local test/deployment certificates. Never install OS trust automatically."""

from datetime import UTC, datetime, timedelta
from ipaddress import ip_address

from cryptography import x509
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives import serialization as ser
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import ExtendedKeyUsageOID
from store import check


def issue_tls(folder, host):
    address = ip_address(host)
    check(
        address.is_private and not address.is_unspecified and not address.is_multicast
    )
    folder.mkdir(mode=0o700, exist_ok=False)
    now = datetime.now(UTC)
    issuer = x509.Name(
        [
            x509.NameAttribute(
                x509.NameOID.COMMON_NAME, "Hejiali household " + folder.name
            )
        ]
    )
    signer = ec.generate_private_key(ec.SECP256R1())

    def build(name, k, ca):
        return (
            x509.CertificateBuilder()
            .subject_name(name)
            .issuer_name(issuer)
            .public_key(k.public_key())
            .add_extension(
                x509.SubjectKeyIdentifier.from_public_key(k.public_key()),
                critical=False,
            )
            .add_extension(
                x509.AuthorityKeyIdentifier.from_issuer_public_key(signer.public_key()),
                critical=False,
            )
            .serial_number(x509.random_serial_number())
            .not_valid_before(now - timedelta(minutes=5))
            .not_valid_after(now + timedelta(days=365))
            .add_extension(
                x509.BasicConstraints(ca=ca, path_length=0 if ca else None),
                critical=True,
            )
            .add_extension(
                x509.KeyUsage(
                    digital_signature=True,
                    content_commitment=False,
                    key_encipherment=False,
                    data_encipherment=False,
                    key_agreement=False,
                    key_cert_sign=ca,
                    crl_sign=ca,
                    encipher_only=False,
                    decipher_only=False,
                ),
                critical=True,
            )
        )

    cert = build(issuer, signer, True).sign(signer, hashes.SHA256())
    (folder / "ca.pem").write_bytes(cert.public_bytes(ser.Encoding.PEM))
    for name, ip in [("admin", ip_address("127.0.0.1")), ("family", address)]:
        key = ec.generate_private_key(ec.SECP256R1())
        subject = x509.Name([x509.NameAttribute(x509.NameOID.COMMON_NAME, str(ip))])
        leaf = (
            build(subject, key, False)
            .add_extension(
                x509.SubjectAlternativeName([x509.IPAddress(ip)]), critical=False
            )
            .add_extension(
                x509.ExtendedKeyUsage([ExtendedKeyUsageOID.SERVER_AUTH]), critical=False
            )
            .sign(signer, hashes.SHA256())
        )
        (folder / (name + ".pem")).write_bytes(leaf.public_bytes(ser.Encoding.PEM))
        path = folder / (name + ".key")
        path.write_bytes(
            key.private_bytes(
                ser.Encoding.PEM, ser.PrivateFormat.PKCS8, ser.NoEncryption()
            )
        )
        path.chmod(0o600)
    return cert.public_bytes(ser.Encoding.DER)
